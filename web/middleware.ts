import { NextResponse, type NextRequest } from "next/server";
import { isRef } from "./app/partners/refs";
import { ownerSignedIn } from "./app/dashboard/auth";

// Affiliate links: cozymacweather.com/<ref> (e.g. /jana), or the older ?ref=jana on any page. The partner is remembered
// for 60 days in a cookie and the visitor lands on the clean address (so sharing it further shares the plain site);
// /buy then tags the Polar checkout with the partner (see app/buy/route.ts; counted on the hidden /partners page).
const COOKIE = "cmw_ref";

function remember(response: NextResponse, ref: string) {
  response.cookies.set(COOKIE, ref, { maxAge: 60 * 24 * 3600, path: "/", sameSite: "lax", secure: true, httpOnly: true });
  return response;
}

/** The owner's dashboard asks for a name and password (Vercel env PARTNERS_USER / PARTNERS_PASSWORD; nothing in
 * the code). Without them set, it stays locked. */
function ownerLogin(request: NextRequest) {
  if (ownerSignedIn(request.headers.get("authorization"))) return null;
  return new NextResponse("Sign in to see this page.", {
    status: 401,
    headers: { "WWW-Authenticate": 'Basic realm="CozyMacWeather dashboard", charset="UTF-8"', "Cache-Control": "no-store" },
  });
}

export function middleware(request: NextRequest) {
  const url = request.nextUrl;
  if (/^\/(dashboard|partners)(\/|$)/.test(url.pathname)) {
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
