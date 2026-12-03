import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { REF, SHARE, affiliateLink, clicksOf, isPartner, ledger, paidTo, sales, salesOf, share, usd } from "../../partners/data";

// A partner's own page: /p/<ref>?t=<token> (the owner copies the link from /partners). Shows what they have earned,
// what was already sent to them and how it is counted.
export const metadata: Metadata = { title: "Your CozyMacWeather earnings", robots: { index: false, follow: false } };
export const dynamic = "force-dynamic";

const day = (ms: number) => new Date(ms).toISOString().slice(0, 10);

export default async function PartnerPage({ params, searchParams }: { params: Promise<{ ref: string }>; searchParams: Promise<{ t?: string }> }) {
  const { ref } = await params;
  const { t } = await searchParams;
  if (!REF.test(ref) || !isPartner(ref, t)) notFound();

  let error: string | null = null;
  const [table, l] = await Promise.all([
    sales().catch((e) => { error = "Sales can't be loaded right now. Please try again later."; console.error(e); return null; }),
    ledger().catch((e) => { error = "Payouts can't be loaded right now. Please try again later."; console.error(e); return null; }),
  ]);
  // A removed partner's token stays valid (it's derived from the key), so their page would otherwise live on:
  // if the ledger loaded and they're no longer on it, this page is gone.
  if (l && !l.partners.includes(ref)) notFound();
  const s = table ? salesOf(table, ref) : { unlimited: 0, family: 0, active: 0, total: 0, months: {} as Record<string, number> };
  const earned = share(s.total);
  const paid = l ? paidTo(l, ref) : 0;
  const owed = Math.max(0, earned - paid);
  const months = Object.entries(s.months).filter(([m]) => m).sort(([a], [b]) => b.localeCompare(a));
  const payouts = l?.payouts.get(ref) ?? [];
  const opened = l ? clicksOf(l, ref) : 0;
  const pct = `${Math.round(SHARE * 100)}%`;

  return (
    <main className="mx-auto max-w-3xl px-5 py-14 leading-relaxed">
      <p className="text-[13px] font-bold uppercase tracking-wide text-[var(--muted)]">CozyMacWeather partner</p>
      <h1 className="display text-4xl font-extrabold">Hi {ref}!</h1>
      {error && <p className="card mt-4 p-4 text-[14px] text-red-700">{error}</p>}

      <div className="mt-8 grid gap-5 sm:grid-cols-3">
        <div className="card p-5 text-center" style={{ background: "#fff6dc" }}>
          <div className="text-[12px] font-bold uppercase tracking-wide text-[#5a5870]">Coming to you</div>
          <div className="display text-4xl font-extrabold">{usd(owed)}</div>
        </div>
        <div className="card p-5 text-center">
          <div className="text-[12px] font-bold uppercase tracking-wide text-[var(--muted)]">Earned so far</div>
          <div className="display text-3xl font-extrabold">{usd(earned)}</div>
        </div>
        <div className="card p-5 text-center">
          <div className="text-[12px] font-bold uppercase tracking-wide text-[var(--muted)]">Already sent</div>
          <div className="display text-3xl font-extrabold">{usd(paid)}</div>
        </div>
      </div>

      <div className="card mt-6 p-6 text-[15px]">
        <p>Your link: <code className="font-bold">{affiliateLink(ref).replace("https://www.", "")}</code>
          <span className="block text-[13px] text-[var(--muted)]">It opens the website; anyone who buys within 60 days counts as your customer.</span></p>
        <p className="mt-2">
          Opened your link: <b>{opened}</b> {opened === 1 ? "person" : "people"} · Customers: <b>{s.unlimited}</b> Unlimited, <b>{s.family}</b> Family Pack · still subscribed: <b>{s.active}</b>
        </p>
        {months.length > 0 && (
          <table className="mt-4 w-full text-left text-[14px]">
            <thead className="text-[12px] uppercase tracking-wide text-[var(--muted)]">
              <tr><th className="py-1">Month</th><th className="py-1">Your customers paid</th><th className="py-1">Your {pct}</th></tr>
            </thead>
            <tbody>
              {months.map(([m, cents]) => (
                <tr key={m} className="border-t border-black/10"><td className="py-1">{m}</td><td className="py-1">{usd(cents)}</td><td className="py-1 font-bold">{usd(share(cents))}</td></tr>
              ))}
            </tbody>
          </table>
        )}
        {payouts.length > 0 && (
          <>
            <h2 className="display mt-6 text-xl font-bold">Payouts sent to you</h2>
            <ul className="mt-2 space-y-1 text-[14px]">
              {payouts.map((p) => <li key={p.pathname}>{day(p.at)}: <b>{usd(p.cents)}</b></li>)}
            </ul>
          </>
        )}
      </div>

      <div className="card mt-6 space-y-3 p-6 text-[15px] text-[#3b3a52]">
        <h2 className="display text-2xl font-bold text-[var(--ink)]">How it&apos;s counted</h2>
        <p><b>Your customers.</b> Anyone who opens your link and buys CozyMacWeather within 60 days (on the same device and browser) is your customer, for Unlimited and for the Family Pack.</p>
        <p><b>Your {pct}.</b> You get {pct} of every payment your customers make: the first month and every month after it, for as long as they stay subscribed.</p>
        <p><b>Of what.</b> The {pct} is counted from what the customer actually paid, after the first-month discount and without sales tax or VAT. Refunded or failed payments don&apos;t count.</p>
        <p><b>Payment fees.</b> Our payment provider (Polar) takes a fee from every payment, and it isn&apos;t the same each time: it depends on the card, the country and the currency. That&apos;s on us. Your {pct} is always counted from the full amount your customer paid, so you get the same share every time, whatever the fee was.</p>
        <p><b>Payouts.</b> In US dollars, sent by hand, usually once a month. Every payout appears on this page, and &quot;Coming to you&quot; is what you&apos;ve earned minus what has already been sent.</p>
        <p className="text-[13px] text-[var(--muted)]">This page updates on its own whenever someone pays. Keep the link to yourself: it&apos;s your private page.</p>
      </div>
    </main>
  );
}
