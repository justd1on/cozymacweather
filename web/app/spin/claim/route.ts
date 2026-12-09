import { redirect } from "next/navigation";
import { cookies, headers } from "next/headers";
import { after } from "next/server";
import { K, count, dayOf, isTestRound } from "../../lib/stats";
import { PRIZES } from "../prizes";
import { readSpin } from "../state";
import { discountId, spinCodes } from "../codes";
import { isActivePartner } from "../../partners/active";

// "Claim my discount" on the prize card: on to a Polar checkout with the prize applied. The prize comes from the
// visitor's own signed cookie, never from the address, so a shared link hands nothing out.
//
// The discount is applied by its Polar id on a checkout created here, with the code field switched off: the code is
// never shown, on our page or Polar's, so there is nothing to copy and pass around. That needs POLAR_ACCESS_TOKEN with
// checkouts:write and discounts:read. Without them it falls back to the giveaway's checkout links with the code in
// the address (works, but Polar then shows the code).
const API = process.env.POLAR_API_BASE || "https://api.polar.sh";
const SUCCESS = "https://www.cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}&from=spin";
const RETURN = "https://www.cozymacweather.com/spin";
// The products, and the giveaway's own checkout links (no preset first-month discount) for the fallback.
const UNLIMITED = { product: "639699e2-5a9b-4582-831b-16cf24f7c720", link: "https://buy.polar.sh/polar_cl_vz821KdXB2anuLJ3iKDmigVNGs4JPB4YHqcnn3t3WQK" };
const FAMILY = { product: "5efcf279-fc16-4f0b-bf90-2f730fdcff30", link: "https://buy.polar.sh/polar_cl_Si8hp9BYaZ7IsBDQEHffpsrFNwJA4zsmi05vL4YbsZ3" };

async function checkout(product: string, discount: string, metadata: Record<string, string>) {
  const token = process.env.POLAR_ACCESS_TOKEN;
  if (!token) return null;
  try {
    const response = await fetch(`${API}/v1/checkouts/`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", Accept: "application/json", "Polar-Version": "2026-10" },
      body: JSON.stringify({ products: [product], discount_id: discount, allow_discount_codes: false, success_url: SUCCESS, return_url: RETURN, metadata }),
      cache: "no-store",
      signal: AbortSignal.timeout(5000),
    });
    if (!response.ok) return null;
    const created: { url?: string } = await response.json();
    return created.url?.startsWith("https://") ? created.url : null;
  } catch {
    return null;
  }
}

export async function GET() {
  const state = await readSpin();
  if (!state.won) redirect("/spin");
  const prize = PRIZES[state.won.index];
  const plan = prize.plan === "family" ? FAMILY : UNLIMITED;
  const code = spinCodes().get(prize.id);
  if (!code) redirect("/spin");

  if (!isTestRound(state.round)) { const h = await headers(), d = dayOf(); after(() => count(h, [], [K.spinClaims(d)])); }
  const metadata: Record<string, string> = { source: "spin", round: state.round ?? "", prize: prize.id };
  // A partner's visitor still earns the partner their share.
  const ref = (await cookies()).get("cmw_ref")?.value;
  if (ref && (await isActivePartner(ref))) metadata.reference_id = ref;

  const id = await discountId(code);
  const url = id ? await checkout(plan.product, id, metadata) : null;
  if (url) redirect(url);

  const fallback = new URL(plan.link);
  fallback.searchParams.set("discount_code", code);
  // (utm_source stays free: /partners reads it as a partner's ref.)
  fallback.searchParams.set("utm_medium", "spin");
  fallback.searchParams.set("utm_campaign", "instagram");
  if (metadata.reference_id) fallback.searchParams.set("reference_id", metadata.reference_id);
  redirect(fallback.toString());
}
