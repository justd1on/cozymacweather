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

/** The prize a code belongs to (index into PRIZES), or -1. */
export function prizeForCode(code: string | undefined) {
  if (!code) return -1;
  const codes = spinCodes();
  return PRIZES.findIndex((p) => codes.get(p.id) === code);
}

type Discount = { code?: string | null; max_redemptions?: number | null; redemptions_count?: number | null; ends_at?: string | null };
let used: { at: number; codes: Set<string> } | null = null;

/** Codes Polar won't take any more (all redemptions used, or past their end date), checked at most once a minute.
 * Needs POLAR_ACCESS_TOKEN with discounts:read; without it (or if Polar can't be reached) nothing counts as used up. */
export async function usedUpCodes(): Promise<Set<string>> {
  if (used && Date.now() - used.at < 60_000) return used.codes;
  const codes = new Set<string>();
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
          const full = d.max_redemptions != null && (d.redemptions_count ?? 0) >= d.max_redemptions;
          const over = d.ends_at != null && Date.parse(d.ends_at) < Date.now();
          if (d.code && (full || over)) codes.add(d.code.toUpperCase());
        }
      }
    } catch {}
  }
  used = { at: Date.now(), codes };
  return codes;
}
