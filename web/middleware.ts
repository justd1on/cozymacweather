import { NextResponse, type NextRequest } from "next/server";
import { isRef } from "./app/partners/refs";

// Affiliate links: cozymacweather.com/<ref> (e.g. /jana), or the older ?ref=jana on any page. The partner is remembered
// for 60 days in a cookie and the visitor lands on the clean address (so sharing it further shares the plain site);
// /buy then tags the Polar checkout with the partner (see app/buy/route.ts; counted on the hidden /partners page).
const COOKIE = "cmw_ref";

function remember(response: NextResponse, ref: string) {
  response.cookies.set(COOKIE, ref, { maxAge: 60 * 24 * 3600, path: "/", sameSite: "lax", secure: true, httpOnly: true });
  return response;
}

/** Same length and same characters, without stopping early (so timing gives nothing away). */
function same(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** The owner's partner page also asks for a name and password (Vercel env PARTNERS_USER / PARTNERS_PASSWORD;
 * nothing in the code). Without them set, it stays locked. */
function ownerLogin(request: NextRequest) {
  const user = process.env.PARTNERS_USER, password = process.env.PARTNERS_PASSWORD;
  const header = request.headers.get("authorization") ?? "";
  if (user && password && header.startsWith("Basic ")) {
    let given = "";
    try { given = atob(header.slice(6)); } catch {}
    const at = given.indexOf(":");
    if (at > 0 && same(given.slice(0, at), user) && same(given.slice(at + 1), password)) return null;
  }
  return new NextResponse("Sign in to see this page.", {
    status: 401,
    headers: { "WWW-Authenticate": 'Basic realm="CozyMacWeather partners", charset="UTF-8"', "Cache-Control": "no-store" },
  });
}

export function middleware(request: NextRequest) {
  const url = request.nextUrl;
  if (url.pathname === "/partners" || url.pathname.startsWith("/partners/")) {
    const locked = ownerLogin(request);
    if (locked) return locked;
  }
  // The affiliate link cozymacweather.com/<ref>: handed on to app/go/[ref]/route.ts (Node runtime, so it can reach the
  // Blob store to count visitors — the Blob SDK doesn't run here on the edge). It sets the cookie and goes home.
  const single = /^\/([A-Za-z0-9_-]{1,32})\/?$/.exec(url.pathname)?.[1]?.toLowerCase();
  if (single && isRef(single)) {
    const go = url.clone();
    go.pathname = `/go/${single}`;
    return NextResponse.rewrite(go);
  }
  const ref = url.searchParams.get("ref")?.toLowerCase();
  if (ref !== undefined) {
    const clean = url.clone();
    clean.searchParams.delete("ref");
    const response = NextResponse.redirect(clean);
    return ref && isRef(ref) ? remember(response, ref) : response;
  }
  return NextResponse.next();
}

// Pages only (not images, scripts, the update feed…).
export const config = { matcher: ["/((?!_next|art/|shots/|updates.json|favicon|icon.png|apple-icon.png).*)"] };
