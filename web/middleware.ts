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

export function middleware(request: NextRequest) {
  const url = request.nextUrl;
  const single = /^\/([A-Za-z0-9_-]{1,32})\/?$/.exec(url.pathname)?.[1]?.toLowerCase();
  if (single && isRef(single)) {
    const home = url.clone();
    home.pathname = "/";
    return remember(NextResponse.redirect(home), single);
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
