import { redirect } from "next/navigation";

// The app's "Unlock Unlimited" buttons and the pricing section land here: on to Polar's checkout.
// POLAR_CHECKOUT_URL is the product's checkout link from the Polar dashboard; set its success URL to
// https://cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}
export function GET() {
  redirect(process.env.POLAR_CHECKOUT_URL || "/#pricing");
}
