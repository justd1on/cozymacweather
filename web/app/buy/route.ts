import { redirect } from "next/navigation";

// The app's "Unlock Unlimited" buttons and the pricing section land here: on to Polar's checkout.
// POLAR_CHECKOUT_URL is the product's checkout link from the Polar dashboard; set its success URL to
// https://www.cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}
// POLAR_DISCOUNT_CODE (optional): the "first month $5 off" discount (duration: once), filled in for the buyer.
export function GET() {
  const checkout = process.env.POLAR_CHECKOUT_URL;
  if (!checkout) redirect("/#pricing");
  const url = new URL(checkout);
  const code = process.env.POLAR_DISCOUNT_CODE;
  if (code) url.searchParams.set("discount_code", code);
  redirect(url.toString());
}
