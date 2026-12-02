import type { Metadata } from "next";
import { notFound } from "next/navigation";

// Hidden affiliate overview: /partners?key=<PARTNERS_KEY>. Without the right key it is a 404.
// Affiliate links are cozymacweather.com/?ref=<id>; /buy passes the id to Polar as reference_id / utm_source,
// and Polar keeps it on the subscription. Needs POLAR_ACCESS_TOKEN with subscriptions:read and orders:read.
export const metadata: Metadata = { title: "Partners", robots: { index: false, follow: false } };
export const dynamic = "force-dynamic";

const API = process.env.POLAR_API_BASE || "https://api.polar.sh";
const ORG = process.env.POLAR_ORGANIZATION_ID || "f90bf8e8-9f26-448f-acae-07152ed3caa6";
const SHARE = Number(process.env.PARTNER_SHARE || 0.7);
// Polar's fee (an estimate for the payout): 4% of the sales + $0.40 per payment.
const afterFees = (net: number, payments: number) => net - net * 0.04 - payments * 40;

type Meta = Record<string, string | number | boolean | undefined>;
type Subscription = { id: string; status?: string; product?: { name?: string }; metadata?: Meta; created_at?: string };
type Order = { subscription_id?: string | null; net_amount?: number; created_at?: string; status?: string; metadata?: Meta };

async function all<T>(path: string, params: Record<string, string>): Promise<T[]> {
  const token = process.env.POLAR_ACCESS_TOKEN;
  if (!token) throw new Error("POLAR_ACCESS_TOKEN is not set");
  const items: T[] = [];
  for (let page = 1; page <= 50; page++) {
    const query = new URLSearchParams({ organization_id: ORG, limit: "100", page: String(page), ...params });
    const r = await fetch(`${API}/v1/${path}/?${query}`, { headers: { Authorization: `Bearer ${token}` }, cache: "no-store" });
    if (!r.ok) throw new Error(`Polar ${path}: HTTP ${r.status} (does the token have ${path}:read?)`);
    const body: { items?: T[]; pagination?: { max_page?: number } } = await r.json();
    items.push(...(body.items ?? []));
    if (page >= (body.pagination?.max_page ?? 1)) break;
  }
  return items;
}

const refOf = (m?: Meta) => {
  const v = m?.reference_id ?? m?.utm_source;
  return typeof v === "string" && v ? v : null;
};
const usd = (cents: number) => `$${(cents / 100).toFixed(2)}`;

type Row = { ref: string; unlimited: number; family: number; active: number; month: number; monthPayments: number; total: number; totalPayments: number };

export default async function Partners({ searchParams }: { searchParams: Promise<{ key?: string; month?: string }> }) {
  const { key, month: wanted } = await searchParams;
  if (!process.env.PARTNERS_KEY || key !== process.env.PARTNERS_KEY) notFound();
  const month = wanted && /^\d{4}-\d{2}$/.test(wanted) ? wanted : new Date().toISOString().slice(0, 7);

  let rows: Row[] = [];
  let error: string | null = null;
  try {
    const [subs, orders] = await Promise.all([all<Subscription>("subscriptions", {}), all<Order>("orders", { status: "paid" })]);
    const bySub = new Map<string, string>();
    const table = new Map<string, Row>();
    const row = (ref: string) => {
      if (!table.has(ref)) table.set(ref, { ref, unlimited: 0, family: 0, active: 0, month: 0, monthPayments: 0, total: 0, totalPayments: 0 });
      return table.get(ref)!;
    };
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
      r.total += net;
      r.totalPayments += net > 0 ? 1 : 0;
      if (o.created_at?.startsWith(month)) { r.month += net; r.monthPayments += net > 0 ? 1 : 0; }
    }
    rows = [...table.values()].sort((a, b) => b.total - a.total);
  } catch (e) {
    error = e instanceof Error ? e.message : String(e);
  }

  const shareOf = (net: number, payments: number) => Math.max(0, Math.round(afterFees(net, payments) * SHARE));
  const prev = (() => { const d = new Date(`${month}-01T00:00:00Z`); d.setUTCMonth(d.getUTCMonth() - 1); return d.toISOString().slice(0, 7); })();
  const next = (() => { const d = new Date(`${month}-01T00:00:00Z`); d.setUTCMonth(d.getUTCMonth() + 1); return d.toISOString().slice(0, 7); })();
  const link = (m: string) => `/partners?key=${encodeURIComponent(key!)}&month=${m}`;

  return (
    <main className="mx-auto max-w-5xl px-5 py-14">
      <h1 className="display text-4xl font-extrabold">Partners</h1>
      <p className="mt-2 text-[15px] text-[var(--muted)]">
        Affiliate link: <code>cozymacweather.com/?ref=name</code> (lowercase letters, digits, - or _). Remembered for 60 days.
      </p>
      <div className="mt-6 flex items-center gap-3 text-[15px]">
        <a className="btn btn-ghost" href={link(prev)}>←</a>
        <b className="display text-2xl">{month}</b>
        <a className="btn btn-ghost" href={link(next)}>→</a>
      </div>
      {error && <p className="card mt-6 p-5 text-[15px] text-red-700">{error}</p>}
      <div className="card mt-6 overflow-x-auto p-2">
        <table className="w-full text-left text-[15px]">
          <thead className="text-[13px] uppercase tracking-wide text-[var(--muted)]">
            <tr>
              <th className="p-3">Partner</th><th className="p-3">Unlimited</th><th className="p-3">Family Pack</th><th className="p-3">Still subscribed</th>
              <th className="p-3">Sales {month}</th><th className="p-3">Pay out {month}</th><th className="p-3">Sales all time</th><th className="p-3">Pay out all time</th>
            </tr>
          </thead>
          <tbody>
            {rows.length === 0 && !error && <tr><td className="p-3 text-[var(--muted)]" colSpan={8}>No sales through partner links yet.</td></tr>}
            {rows.map((r) => (
              <tr key={r.ref} className="border-t border-black/10">
                <td className="p-3 font-bold">{r.ref}</td>
                <td className="p-3">{r.unlimited}</td>
                <td className="p-3">{r.family}</td>
                <td className="p-3">{r.active}</td>
                <td className="p-3">{usd(r.month)}</td>
                <td className="p-3 font-bold">{usd(shareOf(r.month, r.monthPayments))}</td>
                <td className="p-3">{usd(r.total)}</td>
                <td className="p-3">{usd(shareOf(r.total, r.totalPayments))}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="mt-4 text-[13px] text-[var(--muted)]">
        Unlimited / Family Pack: customers who subscribed through the link. Sales: what they paid, without tax and after discounts.
        Pay out: {Math.round(SHARE * 100)}% of sales after Polar&apos;s fee (estimated as 4% + $0.40 per payment).
      </p>
    </main>
  );
}
