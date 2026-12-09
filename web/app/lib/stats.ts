import { createHash } from "node:crypto";

// The website's own counters (visits, downloads, checkout clicks, the wheel), kept in Upstash Redis (Vercel
// Storage → Upstash for Redis; it sets KV_REST_API_URL / KV_REST_API_TOKEN). Server side only.
//
// Anonymous by design: no cookies, nothing stored on the visitor's device. A visitor is counted once a day by a
// fingerprint of IP + browser, hashed with a secret and the date (so it can't be traced back or followed from one day
// to the next) and kept only inside a HyperLogLog, which stores no fingerprints at all — just a count.
// Without Redis connected every counter quietly does nothing.

const URL_ = () => process.env.KV_REST_API_URL || process.env.UPSTASH_REDIS_REST_URL;
const TOKEN = () => process.env.KV_REST_API_TOKEN || process.env.UPSTASH_REDIS_REST_TOKEN;
export const statsReady = () => !!(URL_() && TOKEN());

export type Command = (string | number)[];

/** Runs commands in one round trip; null when Redis isn't there or doesn't answer. */
export async function redis(commands: Command[]): Promise<unknown[] | null> {
  const url = URL_(), token = TOKEN();
  if (!url || !token || !commands.length) return null;
  try {
    const response = await fetch(`${url}/pipeline`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify(commands),
      cache: "no-store",
      signal: AbortSignal.timeout(3000),
    });
    if (!response.ok) return null;
    const results: { result?: unknown; error?: string }[] = await response.json();
    return results.map((r) => (r.error ? null : r.result ?? null));
  } catch {
    return null;
  }
}

/** The day in Prague (where the owner reads the numbers), as YYYY-MM-DD. */
export const dayOf = (date = new Date()) => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Prague" }).format(date);

/** The last `n` days, oldest first, ending today. */
export function lastDays(n: number, end = new Date()) {
  const days: string[] = [];
  for (let i = n - 1; i >= 0; i--) days.push(dayOf(new Date(end.getTime() - i * 86_400_000)));
  return [...new Set(days)];
}

const BOT = /bot|crawl|spider|slurp|preview|facebookexternalhit|headless|lighthouse|pingdom|monitor|curl|wget|python|node-fetch|axios|go-http|java\//i;
export const isBot = (ua: string | null) => !ua || BOT.test(ua);

/** Today's anonymous fingerprint of whoever sent these headers. */
export function visitor(headers: Headers) {
  const ip = (headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || headers.get("x-real-ip") || "";
  const salt = process.env.SPIN_SECRET || process.env.KV_REST_API_TOKEN || "cozymacweather";
  return createHash("sha256").update(`${salt}|${dayOf()}|${ip}|${headers.get("user-agent") ?? ""}`).digest("base64url").slice(0, 22);
}

/** Test spins (the owner's ?test= links, and checks) stay out of the numbers. */
export const isTestRound = (round: string | null | undefined) => !!round && /^(test|claudecheck)/i.test(round);

// The keys, per Prague day.
export const K = {
  views: (d: string) => `v:${d}`, // page views
  visitors: (d: string) => `u:${d}`, // HyperLogLog: unique visitors
  downloads: (d: string) => `d:${d}`, // Download clicks (new people)
  downloaders: (d: string) => `du:${d}`, // HyperLogLog
  updates: (d: string) => `dup:${d}`, // downloads from the app's update popup
  buys: (d: string) => `b:${d}`, // the homepage's checkout buttons (/buy)
  buyers: (d: string) => `bu:${d}`, // HyperLogLog
  spinOpen: (d: string) => `s:open:${d}`, // HyperLogLog: opened /spin with a spin unlocked
  spinLocked: (d: string) => `s:lock:${d}`, // HyperLogLog: opened /spin without (the "bypass" card)
  spinUnlock: (d: string) => `s:unlock:${d}`, // opened the secret ManyChat link
  spins: (d: string) => `s:spin:${d}`,
  spinClaims: (d: string) => `s:claim:${d}`, // HyperLogLog: pressed Claim my discount
  prize: (id: string) => `s:prize:${id}`, // all time, per prize
  round: (r: string) => `s:round:${r}`, // all time, spins per round
  rounds: "s:rounds", // set of round names
};

/** Counts a hit for today: `inc` keys go up by one, `once` keys add today's visitor (unique count). */
export async function count(headers: Headers, inc: string[], once: string[] = []) {
  if (!statsReady() || isBot(headers.get("user-agent"))) return;
  const id = once.length ? visitor(headers) : "";
  await redis([...inc.map((k) => ["INCR", k]), ...once.map((k) => ["PFADD", k, id])]);
}
