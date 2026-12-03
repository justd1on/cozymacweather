import { NextResponse, type NextRequest } from "next/server";
import { notFound } from "next/navigation";
import { isRef } from "../partners/refs";
import { isActivePartner, recordClick } from "../partners/active";

// The affiliate link: cozymacweather.com/<ref>. It remembers the partner for 60 days and sends the visitor on to the
// clean homepage (so the link they share further is just the plain site). Runs in the Node runtime — unlike the edge
// middleware — so it can touch the Blob store to count how many people opened the link.
// Static routes (/, /buy, /download, /privacy, …) and files (/icon.png) take precedence, so this only ever catches
// a bare one-segment path that isn't one of ours.
const COOKIE = "cmw_ref";

export async function GET(request: NextRequest, { params }: { params: Promise<{ ref: string }> }) {
  const { ref } = await params;
  const r = ref.toLowerCase();
  if (!isRef(r)) notFound(); // not a partner name and not a real page → 404, as before

  const home = new URL("/", request.url);
  const res = NextResponse.redirect(home);
  // Count one person the first time a given browser opens this link (deduped by the cookie), and only for a partner
  // who's still on the books — a removed partner's old links stop counting and stop earning.
  const firstTime = request.cookies.get(COOKIE)?.value !== r;
  res.cookies.set(COOKIE, r, { maxAge: 60 * 24 * 3600, path: "/", sameSite: "lax", secure: true, httpOnly: true });
  if (firstTime) { try { if (await isActivePartner(r)) await recordClick(r); } catch {} }
  return res;
}
