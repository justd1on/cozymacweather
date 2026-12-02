import { redirect } from "next/navigation";

// The app's "Unlock Unlimited" buttons and the pricing section land here: on to Polar's checkout.
// POLAR_CHECKOUT_URL is the product's checkout link from the Polar dashboard; set its success URL to
// https://www.cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}
// POLAR_DISCOUNT_CODE (optional): the "first month $5 off" discount (duration: once), filled in for the buyer.
// The checkout link for CozyMacWeather Unlimited (public; the 50% first-month discount is preset on it in Polar).
const CHECKOUT = "https://buy.polar.sh/polar_cl_imjRlMOWAk6OaBxzOjtyh30tiqxUJ1OfQeXfV28M2qb";
// The Family Pack (one key for up to 5 Macs; its 50% first-month discount is preset on the link): /buy?plan=family
const FAMILY_CHECKOUT = "https://buy.polar.sh/polar_cl_jysNTbfv1eRXec3JONOXj9tGj4NAbWIBKpQqN3Bxtwx";

export function GET(request: Request) {
  if (new URL(request.url).searchParams.get("plan") === "family") redirect(FAMILY_CHECKOUT);
  const url = new URL(process.env.POLAR_CHECKOUT_URL || CHECKOUT);
  const code = process.env.POLAR_DISCOUNT_CODE;
  if (code) url.searchParams.set("discount_code", code);
  redirect(url.toString());
}
