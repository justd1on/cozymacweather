import "server-only";
import { createHmac, timingSafeEqual } from "node:crypto";
import { list } from "@vercel/blob";

// Affiliate data, server side only.
// - Sales come from Polar: /buy tags each checkout with the partner's ref (reference_id / utm_source) and Polar keeps it
//   on the subscription. Needs POLAR_ACCESS_TOKEN with subscriptions:read and orders:read.
// - The partners and the payouts already sent live in Vercel Blob (BLOB_STORE_ID or BLOB_READ_WRITE_TOKEN), written into the file names
//   so a listing is all it takes to read them: partners/ref/<ref>, partners/pay/<ref>/<epoch ms>_<cents>.

const API = process.env.POLAR_API_BASE || "https://api.polar.sh";
const ORG = process.env.POLAR_ORGANIZATION_ID || "f90bf8e8-9f26-448f-acae-07152ed3caa6";
export const SHARE = 0.65; // of every payment (after discount, without tax), for as long as the customer stays
export const SLOTS = 5;
export { REF, isRef } from "./refs";
import { REF } from "./refs";
export const SITE = "https://www.cozymacweather.com";

export const usd = (cents: number) => `${cents < 0 ? "−" : ""}$${(Math.abs(cents) / 100).toFixed(2)}`;
export const share = (cents: number) => Math.round(cents * SHARE);

export function isAdmin(key: string | undefined) {
  const secret = process.env.PARTNERS_KEY;
  return !!secret && !!key && key.length === secret.length && timingSafeEqual(Buffer.from(key), Buffer.from(secret));
}

/** The secret in a partner's own page link: tied to their ref, so they can't open anyone else's. */
export function partnerToken(ref: string) {
  return createHmac("sha256", process.env.PARTNERS_KEY || "unset").update(`partner:${ref}`).digest("hex").slice(0, 20);
}
export function isPartner(ref: string, token: string | undefined) {
  const want = partnerToken(ref);
  return !!process.env.PARTNERS_KEY && !!token && token.length === want.length && timingSafeEqual(Buffer.from(token), Buffer.from(want));
}
export const partnerPage = (ref: string) => `${SITE}/p/${ref}?t=${partnerToken(ref)}`;
export const affiliateLink = (ref: string) => `${SITE}/${ref}`;

// ---- Sales (Polar) ----

type Meta = Record<string, string | number | boolean | undefined>;
type Subscription = { id: string; status?: string; product?: { name?: string }; metadata?: Meta };
type Order = { subscription_id?: string | null; net_amount?: number; created_at?: string; metadata?: Meta };

export type Sales = { unlimited: number; family: number; active: number; total: number; months: Record<string, number> };
const emptySales = (): Sales => ({ unlimited: 0, family: 0, active: 0, total: 0, months: {} });

async function all<T>(path: string, params: Record<string, string>): Promise<T[]> {
  const token = process.env.POLAR_ACCESS_TOKEN;
  if (!token) throw new Error("POLAR_ACCESS_TOKEN is not set");
  const items: T[] = [];
  for (let page = 1; page <= 50; page++) {
    const query = new URLSearchParams({ organization_id: ORG, limit: "100", page: String(page), ...params });
    const r = await fetch(`${API}/v1/${path}/?${query}`, { headers: { Authorization: `Bearer ${token}`, "Polar-Version": "2026-10" }, cache: "no-store" });
    if (!r.ok) throw new Error(`Polar ${path}: HTTP ${r.status} (does the token have ${path}:read?)`);
    const body: { items?: T[]; pagination?: { max_page?: number } } = await r.json();
    items.push(...(body.items ?? []));
    if (page >= (body.pagination?.max_page ?? 1)) break;
  }
  return items;
}

const refOf = (m?: Meta) => {
  const v = m?.reference_id ?? m?.utm_source;
  return typeof v === "string" && v ? v.toLowerCase() : null;
};

/** Sales per partner ref: customers by plan, still subscribed, and what their customers paid (cents, per month). */
export async function sales(): Promise<Map<string, Sales>> {
  const [subs, orders] = await Promise.all([all<Subscription>("subscriptions", {}), all<Order>("orders", { status: "paid" })]);
  const bySub = new Map<string, string>();
  const table = new Map<string, Sales>();
  const row = (ref: string) => table.get(ref) ?? table.set(ref, emptySales()).get(ref)!;
  for (const s of subs) {
    const ref = refOf(s.metadata);
    if (!ref) continue;
    bySub.set(s.id, ref);
    const r = row(ref);
    if (/family/i.test(s.product?.name ?? "")) r.family++; else r.unlimited++;
    if (s.status === "active" || s.status === "trialing") r.active++;
  }
  for (const o of orders) {
    const ref = (o.subscription_id && bySub.get(o.subscription_id)) || refOf(o.metadata);
    if (!ref) continue;
    const r = row(ref);
    const net = o.net_amount ?? 0;
    const month = (o.created_at ?? "").slice(0, 7);
    r.total += net;
    r.months[month] = (r.months[month] ?? 0) + net;
  }
  return table;
}
export const salesOf = (table: Map<string, Sales>, ref: string) => table.get(ref) ?? emptySales();

// ---- Partners and payouts (Vercel Blob) ----

export type Payout = { at: number; cents: number; pathname: string };
export type Ledger = { partners: string[]; payouts: Map<string, Payout[]>; clicks: Map<string, number> };

export async function ledger(): Promise<Ledger> {
  // Vercel connects a store either with BLOB_STORE_ID (OIDC, newer stores) or with BLOB_READ_WRITE_TOKEN.
  if (!process.env.BLOB_STORE_ID && !process.env.BLOB_READ_WRITE_TOKEN) throw new Error("No Blob store is connected to the project");
  const blobs: { pathname: string; uploadedAt: Date }[] = [];
  let cursor: string | undefined;
  do {
    const page = await list({ prefix: "partners/", cursor, limit: 1000 });
    blobs.push(...page.blobs);
    cursor = page.hasMore ? page.cursor : undefined;
  } while (cursor);

  const partners: { ref: string; at: number }[] = [];
  const payouts = new Map<string, Payout[]>();
  const clicks = new Map<string, number>();
  for (const b of blobs) {
    const p = b.pathname.split("/");
    if (p[1] === "ref" && p[2] && REF.test(p[2])) partners.push({ ref: p[2], at: new Date(b.uploadedAt).getTime() });
    const m = p[1] === "pay" && p[3] ? /^(\d+)_(\d+)/.exec(p[3]) : null;
    if (m && REF.test(p[2])) {
      const list = payouts.get(p[2]) ?? payouts.set(p[2], []).get(p[2])!;
      list.push({ at: Number(m[1]), cents: Number(m[2]), pathname: b.pathname });
    }
    // One blob per person who opened partners/click/<ref>/<epoch>, so the count is unique people.
    if (p[1] === "click" && p[2] && p[3] && REF.test(p[2])) clicks.set(p[2], (clicks.get(p[2]) ?? 0) + 1);
  }
  for (const l of payouts.values()) l.sort((a, b) => b.at - a.at);
  return { partners: partners.sort((a, b) => a.at - b.at).map((p) => p.ref), payouts, clicks };
}
export const paidTo = (l: Ledger, ref: string) => (l.payouts.get(ref) ?? []).reduce((sum, p) => sum + p.cents, 0);
export const clicksOf = (l: Ledger, ref: string) => l.clicks.get(ref) ?? 0;
