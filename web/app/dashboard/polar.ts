import "server-only";
import { dayOf, isTestRound } from "../lib/stats";

// What the dashboard reads from Polar: orders (payments), subscriptions, checkout sessions and discounts.
// POLAR_ACCESS_TOKEN needs orders:read, subscriptions:read, checkouts:read and discounts:read.

const API = process.env.POLAR_API_BASE || "https://api.polar.sh";
const ORG = process.env.POLAR_ORGANIZATION_ID || "f90bf8e8-9f26-448f-acae-07152ed3caa6";

type Meta = Record<string, string | number | boolean | undefined>;
export type Order = {
  id: string; created_at: string; status?: string; billing_reason?: string; net_amount?: number;
  subscription_id?: string | null; product?: { name?: string } | null; metadata?: Meta;
};
export type Subscription = { id: string; status?: string; created_at?: string; product?: { name?: string } | null; metadata?: Meta };
export type Checkout = { id: string; created_at: string; status?: string; metadata?: Meta; product?: { name?: string } | null };
export type Discount = { id: string; name?: string; code?: string | null; max_redemptions?: number | null; redemptions_count?: number };

/** Every page of a list, newest first, stopping at items older than `since` (ISO) when given. */
async function list<T extends { created_at?: string }>(path: string, since?: string, extra: Record<string, string> = {}): Promise<T[]> {
  const token = process.env.POLAR_ACCESS_TOKEN;
  if (!token) throw new Error("POLAR_ACCESS_TOKEN is not set");
  const items: T[] = [];
  for (let page = 1; page <= 40; page++) {
    // Newest first only where it's needed (orders, checkouts): not every list can be sorted by created_at.
    const query = new URLSearchParams({ organization_id: ORG, limit: "100", page: String(page), ...(since ? { sorting: "-created_at" } : {}), ...extra });
    const r = await fetch(`${API}/v1/${path}/?${query}`, { headers: { Authorization: `Bearer ${token}`, "Polar-Version": "2026-10" }, cache: "no-store" });
    if (!r.ok) {
      const hint = r.status === 401 || r.status === 403 ? ` (does the token have ${path}:read?)` : `: ${(await r.text()).slice(0, 200)}`;
      throw new Error(`Polar ${path}: HTTP ${r.status}${hint}`);
    }
    const body: { items?: T[]; pagination?: { max_page?: number } } = await r.json();
    const got = body.items ?? [];
    items.push(...got);
    if (since && got.some((i) => (i.created_at ?? "") < since)) break;
    if (page >= (body.pagination?.max_page ?? 1)) break;
  }
  return since ? items.filter((i) => (i.created_at ?? "") >= since) : items;
}

export const orders = (since: string) => list<Order>("orders", since);
export const checkouts = (since: string) => list<Checkout>("checkouts", since);
export const subscriptions = () => list<Subscription>("subscriptions");
export const discounts = () => list<Discount & { created_at?: string }>("discounts");

export const isPaid = (o: Order) => o.status === "paid";
/** A new subscriber: the first payment of a subscription (free first months count too, at $0). */
export const isNewSubscriber = (o: Order) => isPaid(o) && o.billing_reason === "subscription_create";
export const isFamily = (name?: string) => /family/i.test(name ?? "");
export const isActive = (s: Subscription) => s.status === "active" || s.status === "trialing";

/** Came through the wheel: checkouts created by "Claim my discount" carry source=spin; the fallback links carry
 * utm_medium=spin. The owner's test rounds don't count. */
export const fromSpin = (m?: Meta) => (m?.source === "spin" || m?.utm_medium === "spin") && !isTestRound(String(m?.round ?? ""));

/** Count per Prague day. */
export function perDay<T extends { created_at?: string }>(items: T[], value: (i: T) => number = () => 1) {
  const byDay = new Map<string, number>();
  for (const i of items) if (i.created_at) { const d = dayOf(new Date(i.created_at)); byDay.set(d, (byDay.get(d) ?? 0) + value(i)); }
  return byDay;
}

export const usd = (cents: number) => `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;
