// Finds the license key Polar issued for a finished checkout (server side only: it needs the access token).
// POLAR_ACCESS_TOKEN: an organization access token with checkouts:read and license_keys:read.
const API = process.env.POLAR_API_BASE || "https://api.polar.sh";

type Checkout = { status?: string; customer_id?: string | null };
type LicenseKey = { key?: string; display_key?: string; customer_id?: string; status?: string; created_at?: string };

export async function licenseFor(checkoutId: string): Promise<string | null> {
  const token = process.env.POLAR_ACCESS_TOKEN;
  if (!token || !/^[\w-]{8,80}$/.test(checkoutId)) return null;
  // Pinned so Polar's default-version switches can't change the responses under us (bump when Polar retires it).
  const headers = { Authorization: `Bearer ${token}`, Accept: "application/json", "Polar-Version": "2026-10" };
  try {
    const checkout: Checkout = await fetch(`${API}/v1/checkouts/${checkoutId}`, { headers, cache: "no-store" }).then((r) => r.json());
    if (!checkout.customer_id || !["succeeded", "confirmed"].includes(checkout.status ?? "")) return null;
    const params = new URLSearchParams({ limit: "100" });
    params.set("organization_id", process.env.POLAR_ORGANIZATION_ID || "f90bf8e8-9f26-448f-acae-07152ed3caa6");
    if (process.env.POLAR_LICENSE_BENEFIT_ID) params.set("benefit_id", process.env.POLAR_LICENSE_BENEFIT_ID);
    const list: { items?: LicenseKey[] } = await fetch(`${API}/v1/license-keys/?${params}`, { headers, cache: "no-store" }).then((r) => r.json());
    const mine = (list.items ?? [])
      .filter((k) => k.customer_id === checkout.customer_id && k.status === "granted" && k.key)
      .sort((a, b) => (b.created_at ?? "").localeCompare(a.created_at ?? ""));
    return mine[0]?.key ?? null;
  } catch {
    return null;
  }
}
