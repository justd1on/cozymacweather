// The Cozy Spin Wheel prizes (the Instagram giveaway at /spin). Edit freely: titles, weights, colours.
//
// The discount codes are NOT here: this repository is public. They come from the Vercel environment variable
// SPIN_CODES, e.g. "p10=SNOW10XXXXX,p20=SNOW20XXXXX,…,family=SNOWFAMILYXXXXX" (id=code, comma-separated; Polar codes are letters and digits only).
// A prize without a code there never comes up, so nobody wins a code that doesn't exist.
// The codes stay on the server: the browser learns a code only by winning it.
//
// Each code is a Polar discount (Catalog → Discounts). The percentages apply every month for a year
// (Duration: Repeating, 12 months), "free month" once, "free year" 100% for 12 months.
//
// weight: how often it comes up, relative to the others (here they add up to 100, so they read as percent).
// big / small: the two lines printed on the wheel slice.  plan: which checkout the code is for.

export type Prize = {
  id: string;
  title: string;
  weight: number;
  big: string;
  small: string;
  color: string;
  candy?: boolean;
  plan?: "family";
};

export const PRIZES: Prize[] = [
  { id: "family", title: "1 month of the Family Pack, FREE", weight: 30, big: "FAMILY", small: "1 MONTH FREE", color: "#e0457b", plan: "family" },
  { id: "p10", title: "10% OFF every month for a year", weight: 18, big: "10%", small: "OFF · 1 YEAR", color: "#3a5bd0" },
  { id: "p20", title: "20% OFF every month for a year", weight: 15, big: "20%", small: "OFF · 1 YEAR", color: "#2f9e62" },
  { id: "p30", title: "30% OFF every month for a year", weight: 11, big: "30%", small: "OFF · 1 YEAR", color: "#e8484a" },
  { id: "month", title: "Your first month FREE", weight: 1.5, big: "FREE", small: "1ST MONTH", color: "#f2a531" },
  { id: "p40", title: "40% OFF every month for a year", weight: 8, big: "40%", small: "OFF · 1 YEAR", color: "#7a4fd0" },
  { id: "p50", title: "50% OFF every month for a year", weight: 6, big: "50%", small: "OFF · 1 YEAR", color: "#1f9fb8" },
  { id: "p60", title: "60% OFF every month for a year", weight: 4, big: "60%", small: "OFF · 1 YEAR", color: "#2f9e62" },
  { id: "year", title: "A WHOLE YEAR FREE", weight: 0.5, big: "FREE", small: "WHOLE YEAR", color: "#ffffff", candy: true },
  { id: "p70", title: "70% OFF every month for a year", weight: 3, big: "70%", small: "OFF · 1 YEAR", color: "#e8484a" },
  { id: "p80", title: "80% OFF every month for a year", weight: 2, big: "80%", small: "OFF · 1 YEAR", color: "#3a5bd0" },
  { id: "p90", title: "90% OFF every month for a year", weight: 1, big: "90%", small: "OFF · 1 YEAR", color: "#f2a531" },
];

/** What the browser may know about each slice: everything except the odds (and never the code). */
export type Slice = Omit<Prize, "weight">;

export const slices = (): Slice[] =>
  PRIZES.map((p) => ({ id: p.id, title: p.title, big: p.big, small: p.small, color: p.color, candy: p.candy, plan: p.plan }));
