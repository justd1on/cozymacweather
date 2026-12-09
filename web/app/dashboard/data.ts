import "server-only";
import { K, dayOf, isTestRound, lastDays, redis, statsReady } from "../lib/stats";
import { PRIZES } from "../spin/prizes";
import { spinCodes } from "../spin/codes";
import * as P from "./polar";

// The dashboard's numbers: the website's own counters (Redis) next to what Polar knows (checkouts, payments).
// Each source can fail on its own; the page then shows what it has and says what's missing.

const num = (v: unknown) => Number(v ?? 0) || 0;
const nums = (v: unknown) => (Array.isArray(v) ? v.map(num) : []);
const sum = (a: number[]) => a.reduce((s, n) => s + n, 0);
const ago = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();
const notTest = (m?: Record<string, unknown>) => !isTestRound(String(m?.round ?? ""));
const message = (e: unknown) => (e instanceof Error ? e.message : String(e));

export type Pair = { cur: number; prev: number };
export type Day = { day: string; visitors: number; views: number; downloads: number; checkouts: number; paid: number };

export type Overview = {
  counting: boolean; // Redis connected
  errors: string[];
  visitors: Pair; views: Pair; downloads: Pair; downloadClicks: Pair; updates: Pair; buyClicks: Pair;
  checkouts: Pair | null; paid: Pair | null; revenue: Pair | null;
  active: { unlimited: number; family: number } | null;
  partnerRevenue: number | null; spins: number; spinBuys: number | null;
  days: Day[];
};

const pair = (cur = 0, prev = 0): Pair => ({ cur, prev });

export async function overview(): Promise<Overview> {
  const all = lastDays(60);
  const cur = all.slice(-30), prev = all.slice(0, -30);
  const inCur = new Set(cur), inPrev = new Set(prev);
  const errors: string[] = [];

  const counters = redis([
    ["MGET", ...cur.map(K.views)], ["MGET", ...prev.map(K.views)],
    ["PFCOUNT", ...cur.map(K.visitors)], ["PFCOUNT", ...prev.map(K.visitors)],
    ["MGET", ...cur.map(K.downloads)], ["MGET", ...prev.map(K.downloads)],
    ["PFCOUNT", ...cur.map(K.downloaders)], ["PFCOUNT", ...prev.map(K.downloaders)],
    ["MGET", ...cur.map(K.updates)], ["MGET", ...prev.map(K.updates)],
    ["MGET", ...cur.map(K.buys)], ["MGET", ...prev.map(K.buys)],
    ["MGET", ...cur.map(K.spins)],
    ...cur.map((d) => ["PFCOUNT", K.visitors(d)]),
  ]);
  const since = ago(61);
  const [r, orders, checkouts, subs] = await Promise.all([
    counters,
    P.orders(since).catch((e) => { errors.push(message(e)); return null; }),
    P.checkouts(since).catch((e) => { errors.push(message(e)); return null; }),
    P.subscriptions().catch((e) => { errors.push(message(e)); return null; }),
  ]);

  const R = r ?? [];
  const views = [nums(R[0]), nums(R[1])], downloads = [nums(R[4]), nums(R[5])];
  const perDayVisitors = R.slice(13).map(num);

  const split = <T extends { created_at?: string }>(items: T[], value: (i: T) => number = () => 1): Pair => {
    const p = pair();
    for (const i of items) {
      const d = i.created_at ? dayOf(new Date(i.created_at)) : "";
      if (inCur.has(d)) p.cur += value(i); else if (inPrev.has(d)) p.prev += value(i);
    }
    return p;
  };

  const realCheckouts = checkouts?.filter((c) => notTest(c.metadata)) ?? null;
  const paidOrders = orders?.filter((o) => P.isPaid(o) && notTest(o.metadata)) ?? null;
  const newSubs = paidOrders?.filter(P.isNewSubscriber) ?? null;
  const checkoutsByDay = realCheckouts ? P.perDay(realCheckouts) : new Map<string, number>();
  const paidByDay = newSubs ? P.perDay(newSubs) : new Map<string, number>();

  // Partner and wheel money in the last 30 days, from what's already loaded.
  const subRef = new Map<string, string>(), spinSubs = new Set<string>();
  for (const s of subs ?? []) {
    const ref = s.metadata?.reference_id ?? s.metadata?.utm_source;
    if (typeof ref === "string" && ref) subRef.set(s.id, ref);
    if (P.fromSpin(s.metadata)) spinSubs.add(s.id);
  }
  const curOrders = paidOrders?.filter((o) => inCur.has(dayOf(new Date(o.created_at)))) ?? null;
  const partnerRevenue = curOrders && subs
    ? sum(curOrders.filter((o) => (o.subscription_id && subRef.has(o.subscription_id)) || o.metadata?.reference_id).map((o) => o.net_amount ?? 0))
    : null;
  const spinBuys = curOrders && subs
    ? curOrders.filter((o) => P.isNewSubscriber(o) && (P.fromSpin(o.metadata) || (!!o.subscription_id && spinSubs.has(o.subscription_id)))).length
    : null;

  const curViews = views[0], curDownloads = downloads[0];
  return {
    counting: statsReady() && r !== null,
    errors,
    visitors: pair(num(R[2]), num(R[3])),
    views: pair(sum(views[0]), sum(views[1])),
    downloads: pair(num(R[6]), num(R[7])),
    downloadClicks: pair(sum(downloads[0]), sum(downloads[1])),
    updates: pair(sum(nums(R[8])), sum(nums(R[9]))),
    buyClicks: pair(sum(nums(R[10])), sum(nums(R[11]))),
    checkouts: realCheckouts ? split(realCheckouts) : null,
    paid: newSubs ? split(newSubs) : null,
    revenue: paidOrders ? split(paidOrders, (o) => o.net_amount ?? 0) : null,
    active: subs ? {
      unlimited: subs.filter((s) => P.isActive(s) && !P.isFamily(s.product?.name)).length,
      family: subs.filter((s) => P.isActive(s) && P.isFamily(s.product?.name)).length,
    } : null,
    partnerRevenue,
    spins: sum(nums(R[12])),
    spinBuys,
    days: cur.map((day, i) => ({
      day, visitors: perDayVisitors[i] ?? 0, views: curViews[i] ?? 0, downloads: curDownloads[i] ?? 0,
      checkouts: checkoutsByDay.get(day) ?? 0, paid: paidByDay.get(day) ?? 0,
    })),
  };
}

// ---- Cozy Spin Wheel ----

export type PrizeRow = { id: string; title: string; color: string; odds: number; won: number; bought: number; used: number | null; max: number | null; hasCode: boolean };
export type RoundRow = { round: string; spins: number; bought: number };
export type SpinDay = { day: string; opened: number; spins: number };

export type Spin = {
  counting: boolean;
  errors: string[];
  opened: number; locked: number; unlocks: number; spins: number; claims: number;
  checkouts: number | null; bought: number | null; revenue: number | null; stillSubscribed: number | null;
  prizes: PrizeRow[]; rounds: RoundRow[]; days: SpinDay[];
};

export async function spin(): Promise<Spin> {
  const all = lastDays(90), recent = all.slice(-30);
  const errors: string[] = [];
  const since = ago(91);

  const first = redis([
    ["PFCOUNT", ...all.map(K.spinOpen)],
    ["PFCOUNT", ...all.map(K.spinLocked)],
    ["MGET", ...all.map(K.spinUnlock)],
    ["MGET", ...all.map(K.spins)],
    ["PFCOUNT", ...all.map(K.spinClaims)],
    ["MGET", ...PRIZES.map((p) => K.prize(p.id))],
    ["SMEMBERS", K.rounds],
    ...recent.map((d) => ["PFCOUNT", K.spinOpen(d)]),
  ]);
  const [r, orders, subs, discounts, checkouts] = await Promise.all([
    first,
    P.orders(since).catch((e) => { errors.push(message(e)); return null; }),
    P.subscriptions().catch((e) => { errors.push(message(e)); return null; }),
    P.discounts().catch((e) => { errors.push(message(e)); return null; }),
    P.checkouts(since).catch((e) => { errors.push(message(e)); return null; }),
  ]);
  const R = r ?? [];
  const roundNames = (Array.isArray(R[6]) ? (R[6] as string[]) : []).filter((x) => !isTestRound(x)).sort();
  const roundSpins = roundNames.length ? nums((await redis([["MGET", ...roundNames.map(K.round)]]))?.[0]) : [];

  // Purchases through the wheel: the first payment of a subscription whose checkout came from "Claim my discount".
  const spinSubs = new Map<string, P.Subscription>();
  for (const s of subs ?? []) if (P.fromSpin(s.metadata)) spinSubs.set(s.id, s);
  const meta = (o: P.Order) => (o.subscription_id && spinSubs.get(o.subscription_id)?.metadata) || o.metadata;
  const spinOrders = orders && subs ? orders.filter((o) => P.isPaid(o) && P.fromSpin(meta(o))) : null;
  const firsts = spinOrders?.filter(P.isNewSubscriber) ?? null;

  const boughtBy = (key: "prize" | "round", value: string) => firsts?.filter((o) => String(meta(o)?.[key] ?? "") === value).length ?? 0;
  const codes = spinCodes();
  const byCode = new Map((discounts ?? []).filter((d) => d.code).map((d) => [d.code!.toUpperCase(), d]));
  const totalWeight = sum(PRIZES.map((p) => p.weight));
  const won = nums(R[5]);
  const spinsPerDay = nums(R[3]).slice(-30);

  return {
    counting: statsReady() && r !== null,
    errors,
    opened: num(R[0]), locked: num(R[1]), unlocks: sum(nums(R[2])), spins: sum(nums(R[3])), claims: num(R[4]),
    checkouts: checkouts ? checkouts.filter((c) => P.fromSpin(c.metadata)).length : null,
    bought: firsts ? firsts.length : null,
    revenue: spinOrders ? sum(spinOrders.map((o) => o.net_amount ?? 0)) : null,
    stillSubscribed: subs ? [...spinSubs.values()].filter(P.isActive).length : null,
    prizes: PRIZES.map((p, i) => {
      const d = codes.get(p.id) ? byCode.get(codes.get(p.id)!.toUpperCase()) : undefined;
      return {
        id: p.id, title: p.title, color: p.color, odds: (p.weight / totalWeight) * 100, won: won[i] ?? 0,
        bought: boughtBy("prize", p.id), hasCode: codes.has(p.id),
        used: d ? d.redemptions_count ?? 0 : null, max: d ? d.max_redemptions ?? null : null,
      };
    }),
    rounds: roundNames.map((round, i) => ({ round, spins: roundSpins[i] ?? 0, bought: boughtBy("round", round) })),
    days: recent.map((day, i) => ({ day, opened: num(R[7 + i]), spins: spinsPerDay[i] ?? 0 })),
  };
}
