import { NextResponse, after, type NextRequest } from "next/server";
import { K, count, dayOf, isTestRound, redis } from "../lib/stats";
import { FORCE, UNLOCKED, cleanRound, cookieOptions, sameSecret } from "../spin/state";
import { PRIZES } from "../spin/prizes";

// The secret link in the ManyChat buttons: /unlock-cmw8492x?round=1. It unlocks a spin for that round (a 30-day
// cookie) and moves on to /spin at once, so the secret address never stays in the address bar. A new Reel gets
// ?round=2 and everyone gets one more spin.
export function GET(request: NextRequest) {
  const round = cleanRound(request.nextUrl.searchParams.get("round")) ?? "1";
  const response = NextResponse.redirect(new URL("/spin", request.url), 302);
  response.cookies.set(UNLOCKED, round, cookieOptions(30));
  // A test spin (see FORCE in spin/state.ts): only with the secret key, and only for the next half hour.
  const key = process.env.SPIN_TEST_KEY, test = request.nextUrl.searchParams.get("test"), prize = request.nextUrl.searchParams.get("prize");
  if (key && key.length >= 16 && test && sameSecret(test, key) && PRIZES.some((p) => p.id === prize)) {
    response.cookies.set(FORCE, `${key}:${prize}`, { ...cookieOptions(1), maxAge: 30 * 60 });
  }
  // For the dashboard (test links stay out): who opened the link, and which rounds exist.
  const forced = response.cookies.get(FORCE);
  if (!forced && !isTestRound(round)) {
    const headers = request.headers, d = dayOf();
    after(async () => { await count(headers, [K.spinUnlock(d)]); await redis([["SADD", K.rounds, round]]); });
  }
  response.headers.set("Cache-Control", "no-store");
  response.headers.set("X-Robots-Tag", "noindex, nofollow");
  return response;
}
