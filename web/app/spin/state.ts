import { createHmac } from "node:crypto";
import { cookies } from "next/headers";
import { PRIZES } from "./prizes";

// Cookies of the giveaway. cmw_unlocked=<round> comes from the secret link (app/unlock-cmw8492x/route.ts);
// after the spin, cmw_spun=<round> and cmw_prize_<round>=<prize id>.<signature>.
export const UNLOCKED = "cmw_unlocked";
export const SPUN = "cmw_spun";
export const prizeCookie = (round: string) => `cmw_prize_${round}`;

/** A round is a short name from the ManyChat link (?round=2); anything else is ignored. */
export const cleanRound = (value: string | null | undefined) => (value && /^[A-Za-z0-9_-]{1,24}$/.test(value) ? value : null);

export const cookieOptions = (days: number) => ({
  path: "/",
  maxAge: 60 * 60 * 24 * days,
  sameSite: "lax" as const,
  httpOnly: true,
  secure: process.env.NODE_ENV === "production",
});

// Test spins: /unlock-cmw8492x?round=test1&test=<SPIN_TEST_KEY>&prize=month makes that one spin land on `prize`
// (any prize id from prizes.ts). SPIN_TEST_KEY is a secret in the Vercel environment; without it, or with a wrong key,
// the link is an ordinary unlock. The cookie carries the key, so nobody can make one up.
export const FORCE = "cmw_force";

/** Same text, compared without stopping early (so timing gives nothing away). */
export function sameSecret(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** The prize id a valid test cookie asks for, or null. */
export function forcedPrize(cookie: string | undefined) {
  const key = process.env.SPIN_TEST_KEY;
  if (!key || key.length < 16 || !cookie) return null;
  const at = cookie.lastIndexOf(":");
  return at > 0 && sameSecret(cookie.slice(0, at), key) ? cookie.slice(at + 1) : null;
}

export type SpinState = { round: string | null; used: boolean; won: { index: number } | null };

// The prize cookie names the prize, signed with a server secret, so editing it ("year"!) gets nothing. The discount
// code itself never leaves the server: "Claim my discount" applies it to the checkout by its Polar id.
const secret = () => process.env.SPIN_SECRET || process.env.POLAR_ACCESS_TOKEN || "cozymacweather-dev";
const signature = (round: string, id: string) => createHmac("sha256", secret()).update(`${round}:${id}`).digest("base64url").slice(0, 32);
export const prizeToken = (round: string, id: string) => `${id}.${signature(round, id)}`;

function prizeFromToken(round: string, token: string | undefined) {
  if (!token) return -1;
  const dot = token.lastIndexOf(".");
  const id = token.slice(0, dot);
  if (dot <= 0 || !sameSecret(token.slice(dot + 1), signature(round, id))) return -1;
  return PRIZES.findIndex((p) => p.id === id);
}

/** Where this visitor stands. */
export async function readSpin(): Promise<SpinState> {
  const jar = await cookies();
  const round = cleanRound(jar.get(UNLOCKED)?.value);
  if (!round) return { round: null, used: false, won: null };
  if (jar.get(SPUN)?.value !== round) return { round, used: false, won: null };
  const index = prizeFromToken(round, jar.get(prizeCookie(round))?.value);
  return { round, used: true, won: index >= 0 ? { index } : null };
}
