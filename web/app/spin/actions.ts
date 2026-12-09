"use server";
import { cookies, headers } from "next/headers";
import { after } from "next/server";
import { K, count, dayOf, isTestRound } from "../lib/stats";
import { PRIZES } from "./prizes";
import { spinCodes, usedUpCodes } from "./codes";
import { FORCE, SPUN, cookieOptions, forcedPrize, prizeCookie, prizeToken, readSpin } from "./state";

export type SpinResult = { ok: true; index: number } | { ok: false; reason: "locked" | "used" | "empty" };

/** The spin itself. The server picks the prize (weighted), so the browser can't choose its own slice; the wheel then
 * only animates to it. Prizes without a code, or whose code Polar has used up, are left out of the draw. */
export async function spin(): Promise<SpinResult> {
  const state = await readSpin();
  if (!state.round) return { ok: false, reason: "locked" };
  if (state.used) return state.won ? { ok: true, ...state.won } : { ok: false, reason: "used" };

  const codes = spinCodes();
  const usedUp = await usedUpCodes();
  const open = PRIZES.map((p, index) => ({ index, weight: Math.max(0, p.weight), code: codes.get(p.id) }))
    .filter((p): p is { index: number; weight: number; code: string } => !!p.code && p.weight > 0 && !usedUp.has(p.code.toUpperCase()));
  const total = open.reduce((sum, p) => sum + p.weight, 0);
  if (!open.length || total <= 0) return { ok: false, reason: "empty" };

  let roll = (crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32) * total;
  let pick = open[open.length - 1];
  for (const p of open) {
    roll -= p.weight;
    if (roll < 0) { pick = p; break; }
  }

  const jar = await cookies();
  // A test spin from the owner's secret link lands on the prize it names (used once).
  const forced = forcedPrize(jar.get(FORCE)?.value);
  if (!forced && !isTestRound(state.round)) {
    // For the dashboard: one more spin, which prize, which round.
    const h = await headers(), d = dayOf(), round = state.round, prize = PRIZES[pick.index].id;
    after(() => count(h, [K.spins(d), K.prize(prize), K.round(round)]));
  }
  if (forced) {
    const index = PRIZES.findIndex((p) => p.id === forced), code = codes.get(forced);
    if (index >= 0 && code) pick = { index, weight: 0, code };
    jar.delete(FORCE);
  }
  jar.set(SPUN, state.round, cookieOptions(60));
  jar.set(prizeCookie(state.round), prizeToken(state.round, PRIZES[pick.index].id), cookieOptions(60));
  return { ok: true, index: pick.index };
}
