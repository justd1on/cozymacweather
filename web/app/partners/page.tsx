import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { addPartner, deletePayout, recordPayout, removePartner } from "./actions";
import { SHARE, SLOTS, affiliateLink, clicksOf, isAdmin, ledger, paidTo, partnerPage, sales, salesOf, share, usd, type Ledger, type Sales } from "./data";

// Hidden affiliate overview for the owner: /partners?key=<PARTNERS_KEY>. Without the right key it is a 404.
// A box per partner (what they earned, what was sent, what is still owed, a form to record a payout) and a monthly table.
export const metadata: Metadata = { title: "Partners", robots: { index: false, follow: false } };
export const dynamic = "force-dynamic";

const month0 = () => new Date().toISOString().slice(0, 7);
const FIRST_MONTH = "2026-12"; // the app went on sale this month: nothing to show before it
const shift = (month: string, by: number) => {
  const d = new Date(`${month}-01T00:00:00Z`);
  d.setUTCMonth(d.getUTCMonth() + by);
  return d.toISOString().slice(0, 7);
};
const day = (ms: number) => new Date(ms).toISOString().slice(0, 10);

function Hidden({ k, month }: { k: string; month: string }) {
  return (<><input type="hidden" name="key" value={k} /><input type="hidden" name="month" value={month} /></>);
}

function Copy({ label, value }: { label: string; value: string }) {
  return (
    <label className="block text-[12px] text-[var(--muted)]">
      {label}
      <input readOnly value={value} className="mt-0.5 w-full rounded-lg border border-black/10 bg-white/70 px-2 py-1 font-mono text-[12px] text-[var(--ink)]" />
    </label>
  );
}

function PartnerBox({ ref_, s, l, k, month }: { ref_: string; s: Sales; l: Ledger; k: string; month: string }) {
  const earned = share(s.total);
  const paid = paidTo(l, ref_);
  const owed = earned - paid;
  const payouts = l.payouts.get(ref_) ?? [];
  return (
    <div className="card flex flex-col gap-3 p-5">
      <div className="flex items-baseline justify-between gap-2">
        <h2 className="display text-2xl font-bold">{ref_}</h2>
        <form action={removePartner}>
          <Hidden k={k} month={month} /><input type="hidden" name="ref" value={ref_} />
          <button className="text-[12px] text-[var(--muted)] underline" title="Removes the box; sales and payouts stay on record">remove</button>
        </form>
      </div>
      <div className="rounded-xl bg-[#fff6dc] p-3 text-center">
        <div className="text-[12px] font-bold uppercase tracking-wide text-[#5a5870]">To pay now</div>
        <div className="display text-4xl font-extrabold">{usd(Math.max(0, owed))}</div>
        {owed < 0 && <div className="text-[12px] text-[#5a5870]">paid {usd(-owed)} ahead</div>}
      </div>
      <dl className="grid grid-cols-2 gap-x-3 gap-y-1 text-[14px]">
        <dt className="text-[var(--muted)]">Earned ({Math.round(SHARE * 100)}%)</dt><dd className="text-right font-bold">{usd(earned)}</dd>
        <dt className="text-[var(--muted)]">Already sent</dt><dd className="text-right font-bold">{usd(paid)}</dd>
        <dt className="text-[var(--muted)]">Their sales</dt><dd className="text-right">{usd(s.total)}</dd>
        <dt className="text-[var(--muted)]">Sales {month}</dt><dd className="text-right">{usd(s.months[month] ?? 0)}</dd>
        <dt className="text-[var(--muted)]">Opened their link</dt><dd className="text-right">{clicksOf(l, ref_)} {clicksOf(l, ref_) === 1 ? "person" : "people"}</dd>
        <dt className="text-[var(--muted)]">Customers</dt><dd className="text-right">{s.unlimited} Unlimited · {s.family} Family</dd>
        <dt className="text-[var(--muted)]">Still subscribed</dt><dd className="text-right">{s.active}</dd>
      </dl>
      <form action={recordPayout} className="flex gap-2">
        <Hidden k={k} month={month} /><input type="hidden" name="ref" value={ref_} />
        <input name="amount" inputMode="decimal" required placeholder={owed > 0 ? (owed / 100).toFixed(2) : "0.00"} aria-label="Amount sent in dollars"
          className="min-w-0 flex-1 rounded-lg border border-black/15 bg-white px-3 py-2 text-[14px]" />
        <button className="rounded-lg bg-[var(--ink)] px-3 py-2 text-[13px] font-bold text-white">I sent $</button>
      </form>
      {payouts.length > 0 && (
        <ul className="space-y-1 text-[13px]">
          {payouts.map((p) => (
            <li key={p.pathname} className="flex items-center justify-between gap-2">
              <span>{day(p.at)}</span><b>{usd(p.cents)}</b>
              <form action={deletePayout}>
                <Hidden k={k} month={month} /><input type="hidden" name="pathname" value={p.pathname} />
                <button className="text-[var(--muted)]" title="Delete this entry (a mistake)">×</button>
              </form>
            </li>
          ))}
        </ul>
      )}
      <div className="mt-auto space-y-2 border-t border-black/10 pt-3">
        <Copy label="Their affiliate link (for videos)" value={affiliateLink(ref_)} />
        <Copy label="Their own page (send it to them)" value={partnerPage(ref_)} />
      </div>
    </div>
  );
}

export default async function Partners({ searchParams }: { searchParams: Promise<{ key?: string; month?: string; problem?: string }> }) {
  const { key, month: wanted, problem } = await searchParams;
  if (!isAdmin(key)) notFound();
  const k = key!;
  const now = month0();
  const asked = wanted && /^\d{4}-\d{2}$/.test(wanted) ? wanted : now;
  const month = asked < FIRST_MONTH ? FIRST_MONTH : asked > now ? now : asked;

  let table = new Map<string, Sales>();
  let l: Ledger = { partners: [], payouts: new Map(), clicks: new Map() };
  const errors: string[] = [];
  await Promise.all([
    sales().then((t) => { table = t; }, (e) => { errors.push(String(e instanceof Error ? e.message : e)); }),
    ledger().then((x) => { l = x; }, (e) => { errors.push(String(e instanceof Error ? e.message : e)); }),
  ]);
  const others = [...table.keys()].filter((r) => !l.partners.includes(r));
  const link = (m: string) => `/partners?key=${encodeURIComponent(k)}&month=${m}`;

  return (
    <main className="mx-auto max-w-6xl px-5 py-14">
      <h1 className="display text-4xl font-extrabold">Partners</h1>
      <p className="mt-2 text-[15px] text-[var(--muted)]">
        Partners get {Math.round(SHARE * 100)}% of everything their customers pay (after discount, without tax), for as long as they stay subscribed.
      </p>
      <div className="mt-5 flex items-center gap-3 text-[15px]">
        {month > FIRST_MONTH && <a className="btn btn-ghost" href={link(shift(month, -1))}>←</a>}
        <b className="display text-2xl">{month}</b>
        {month < now && <a className="btn btn-ghost" href={link(shift(month, 1))}>→</a>}
      </div>
      {problem && <p className="card mt-4 p-4 text-[14px] font-bold">{problem.slice(0, 200)}</p>}
      {errors.map((e) => <p key={e} className="card mt-4 p-4 text-[14px] text-red-700">{e}</p>)}

      <div className="mt-6 grid gap-6 sm:grid-cols-2 lg:grid-cols-3">
        {l.partners.map((r) => <PartnerBox key={r} ref_={r} s={salesOf(table, r)} l={l} k={k} month={month} />)}
        {Array.from({ length: Math.max(0, SLOTS - l.partners.length) }, (_, i) => (
          <form key={i} action={addPartner} className="card flex flex-col justify-center gap-3 border-dashed p-5 opacity-80">
            <Hidden k={k} month={month} />
            <h2 className="display text-xl font-bold">Empty slot</h2>
            <input name="ref" required pattern="[a-z0-9_\-]{1,32}" placeholder="name, e.g. jana"
              className="rounded-lg border border-black/15 bg-white px-3 py-2 text-[14px]" />
            <p className="text-[12px] text-[var(--muted)]">Lowercase letters, digits, - or _. Their link becomes cozymacweather.com/name</p>
            <button className="btn">Add partner</button>
          </form>
        ))}
      </div>

      {others.length > 0 && (
        <div className="card mt-8 p-5 text-[14px]">
          <h2 className="display text-xl font-bold">Sales through other links</h2>
          <p className="mt-1 text-[var(--muted)]">Refs that aren&apos;t in a box (add one with the same name to track payouts).</p>
          <ul className="mt-3 space-y-1">
            {others.map((r) => { const s = salesOf(table, r); return (
              <li key={r}><b>{r}</b>: {usd(s.total)} sales, earned {usd(share(s.total))} · {s.unlimited} Unlimited, {s.family} Family</li>
            ); })}
          </ul>
        </div>
      )}
    </main>
  );
}
