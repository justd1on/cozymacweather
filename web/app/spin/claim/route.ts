import { redirect } from "next/navigation";
import { cookies } from "next/headers";
import { PRIZES } from "../prizes";
import { readSpin } from "../state";
import { isActivePartner } from "../../partners/active";

// "Claim my discount" on the prize card: on to Polar's checkout with the code this visitor won, filled in.
// The code comes from their own cookie, never from the address, so a shared link can't hand out a prize.
//
// The giveaway has its own checkout links WITHOUT the 50% first-month discount of the main page (one discount per
// checkout: the prize is the deal). They send buyers to
// https://www.cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}&from=spin  (the thanks page then leads with Download).
// SPIN_CHECKOUT_URL / SPIN_FAMILY_CHECKOUT_URL (Vercel) override the links below.
const CHECKOUT = "https://buy.polar.sh/polar_cl_imjRlMOWAk6OaBxzOjtyh30tiqxUJ1OfQeXfV28M2qb"; // TODO: the giveaway's own link
const FAMILY_CHECKOUT = "https://buy.polar.sh/polar_cl_jysNTbfv1eRXec3JONOXj9tGj4NAbWIBKpQqN3Bxtwx"; // TODO: the giveaway's own link

export async function GET() {
  const state = await readSpin();
  if (!state.won) redirect("/spin");
  const family = PRIZES[state.won.index].plan === "family";
  const url = new URL(family ? process.env.SPIN_FAMILY_CHECKOUT_URL || FAMILY_CHECKOUT : process.env.SPIN_CHECKOUT_URL || CHECKOUT);
  url.searchParams.set("discount_code", state.won.code);
  url.searchParams.set("utm_source", "instagram");
  url.searchParams.set("utm_medium", "spin");
  url.searchParams.set("utm_campaign", `round-${state.round}`);
  // A partner's visitor still earns the partner their share.
  const ref = (await cookies()).get("cmw_ref")?.value;
  if (ref && (await isActivePartner(ref))) url.searchParams.set("reference_id", ref);
  redirect(url.toString());
}
