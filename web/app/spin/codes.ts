import { PRIZES } from "./prizes";

// The discount codes, from the Vercel environment (SPIN_CODES="p10=SNOW10-XXXXX,…"); never in this public repository.
// Server side only.

const API = process.env.POLAR_API_BASE || "https://api.polar.sh";

/** id → code. In development, prizes without a code get a stand-in so the wheel can be tried. */
export function spinCodes(): Map<string, string> {
  const codes = new Map<string, string>();
  for (const pair of (process.env.SPIN_CODES ?? "").split(",")) {
    const [id, code] = pair.split("=").map((s) => s?.trim());
    if (id && code && /^[A-Za-z0-9_-]{2,40}$/.test(code)) codes.set(id, code);
  }
  if (process.env.NODE_ENV !== "production") for (const p of PRIZES) if (!codes.has(p.id)) codes.set(p.id, `DEV-${p.id.toUpperCase()}`);
  return codes;
}

type Discount = { id?: string; code?: string | null; max_redemptions?: number | null; redemptions_count?: number | null; ends_at?: string | null };
type Known = { at: number; byCode: Map<string, { id: string; usedUp: boolean }> };
let known: Known | null = null;

/** Polar's discounts by code (upper case): their id, and whether Polar would still take them (redemptions left, not
 * ended). Read at most once a minute. Needs POLAR_ACCESS_TOKEN with discounts:read; without it, nothing is known. */
async function discounts(): Promise<Known["byCode"]> {
  if (known && Date.now() - known.at < 60_000) return known.byCode;
  const byCode: Known["byCode"] = new Map();
  const token = process.env.POLAR_ACCESS_TOKEN;
  if (token) {
    try {
      const params = new URLSearchParams({ limit: "100" });
      params.set("organization_id", process.env.POLAR_ORGANIZATION_ID || "f90bf8e8-9f26-448f-acae-07152ed3caa6");
      const response = await fetch(`${API}/v1/discounts/?${params}`, {
        headers: { Authorization: `Bearer ${token}`, Accept: "application/json", "Polar-Version": "2026-10" },
        cache: "no-store",
        signal: AbortSignal.timeout(2500),
      });
      if (response.ok) {
        const list: { items?: Discount[] } = await response.json();
        for (const d of list.items ?? []) {
          if (!d.code || !d.id) continue;
          const full = d.max_redemptions != null && (d.redemptions_count ?? 0) >= d.max_redemptions;
          const over = d.ends_at != null && Date.parse(d.ends_at) < Date.now();
          byCode.set(d.code.toUpperCase(), { id: d.id, usedUp: full || over });
        }
      }
    } catch {}
  }
  known = { at: Date.now(), byCode };
  return byCode;
}

/** Codes Polar won't take any more; if Polar can't be asked, none (the wheel then draws from every prize). */
export async function usedUpCodes(): Promise<Set<string>> {
  const codes = new Set<string>();
  for (const [code, d] of await discounts()) if (d.usedUp) codes.add(code);
  return codes;
}

/** Polar's id for a code, to apply it to a checkout without showing it. */
export async function discountId(code: string) {
  return (await discounts()).get(code.toUpperCase())?.id ?? null;
}
