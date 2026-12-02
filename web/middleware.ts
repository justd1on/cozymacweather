import { NextResponse, type NextRequest } from "next/server";

// Affiliate links: any page with ?ref=<id> (e.g. cozymacweather.com/?ref=jana) remembers who sent the visitor
// for 60 days; /buy then tags the Polar checkout with it (see app/buy/route.ts, counted on the hidden /partners page).
const REF_COOKIE = "cmw_ref";
const REF = /^[a-z0-9_-]{1,32}$/;

export function middleware(request: NextRequest) {
  const ref = request.nextUrl.searchParams.get("ref")?.toLowerCase();
  const response = NextResponse.next();
  if (ref && REF.test(ref)) {
    response.cookies.set(REF_COOKIE, ref, { maxAge: 60 * 24 * 3600, path: "/", sameSite: "lax", secure: true, httpOnly: true });
  }
  return response;
}

// Pages only (not images, scripts, the update feed…).
export const config = { matcher: ["/((?!_next|art|shots|updates.json|favicon|icon|apple-icon).*)"] };
