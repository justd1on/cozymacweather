import { redirect } from "next/navigation";
import { cookies } from "next/headers";
import { after } from "next/server";
import { isActivePartner } from "../partners/active";
import { K, count, dayOf } from "../lib/stats";

// The app's "Unlock" buttons and the pricing section land here: on to Polar's checkout.
// Both checkout links have the 50% first-month discount preset in Polar and send buyers to
// https://www.cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}
// POLAR_CHECKOUT_URL (optional) overrides the Unlimited link; POLAR_DISCOUNT_CODE (optional) prefills a code.
const CHECKOUT = "https://buy.polar.sh/polar_cl_imjRlMOWAk6OaBxzOjtyh30tiqxUJ1OfQeXfV28M2qb";
// The Family Pack (one key for up to 5 Macs): /buy?plan=family
const FAMILY_CHECKOUT = "https://buy.polar.sh/polar_cl_jysNTbfv1eRXec3JONOXj9tGj4NAbWIBKpQqN3Bxtwx";

export async function GET(request: Request) {
  const params = new URL(request.url).searchParams;
  const headers = request.headers, d = dayOf();
  after(() => count(headers, [K.buys(d)], [K.buyers(d)])); // for the dashboard
  const family = params.get("plan") === "family";
  const url = new URL(family ? FAMILY_CHECKOUT : process.env.POLAR_CHECKOUT_URL || CHECKOUT);
  const code = process.env.POLAR_DISCOUNT_CODE;
  if (code && !family) url.searchParams.set("discount_code", code);

  // An affiliate's visitor (?ref=… now, or the cookie from an earlier visit): Polar keeps these on the order and
  // the subscription, and /partners counts them.
  const fromLink = params.get("ref")?.toLowerCase();
  const ref = fromLink && /^[a-z0-9_-]{1,32}$/.test(fromLink) ? fromLink : (await cookies()).get("cmw_ref")?.value;
  // Only credit a partner who's still on the books — a removed partner's old links and cookies stop earning.
  if (ref && (await isActivePartner(ref))) {
    url.searchParams.set("reference_id", ref);
    url.searchParams.set("utm_source", ref);
    url.searchParams.set("utm_medium", "affiliate");
  }
  redirect(url.toString());
}
