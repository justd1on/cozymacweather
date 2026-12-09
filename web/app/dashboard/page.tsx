import { overview } from "./data";
import { Bars, Big, Funnel, Notices, PageTitle, Panel, Stat, fmt, money, pct } from "./ui";

// Overview: the last 30 days next to the 30 before, the visitor chart and the way from a visit to a payment.

export default async function Dashboard() {
  const o = await overview();
  const subs = o.active ? o.active.unlimited + o.active.family : null;

  return (
    <>
      <PageTitle kicker="Developer Dashboard" title="The last 30 days">
        Visits and downloads are counted by the website itself (anonymous, no cookies, bots left out). Checkouts and payments come
        straight from Polar. Your own test spins don&apos;t count.
      </PageTitle>
      <Notices counting={o.counting} errors={o.errors} />

      <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-4">
        <Stat label="Visitors" value={fmt(o.visitors.cur)} cur={o.visitors.cur} prev={o.visitors.prev}
          sub={<>{fmt(o.views.cur)} page views</>} />
        <Stat label="Downloaded the app" value={fmt(o.downloads.cur)} cur={o.downloads.cur} prev={o.downloads.prev} accent="var(--berry)"
          sub={<>{pct(o.downloads.cur, o.visitors.cur)} of visitors · {fmt(o.updates.cur)} updates</>} />
        <Stat label="Reached checkout" value={fmt(o.checkouts?.cur ?? 0)} cur={o.checkouts?.cur} prev={o.checkouts?.prev} accent="#4f7cf0"
          missing={o.checkouts ? undefined : "Polar checkouts can't be read (the token needs checkouts:read)."}
          sub={<>Polar checkout pages opened · {fmt(o.buyClicks.cur)} Buy clicks</>} />
        <Stat label="Paid" value={fmt(o.paid?.cur ?? 0)} cur={o.paid?.cur} prev={o.paid?.prev} accent="#3fbf74"
          missing={o.paid ? undefined : "Polar orders can't be read (the token needs orders:read)."}
          sub={<>new subscribers · {money(o.revenue?.cur ?? 0)} earned</>} />
      </div>

      <div className="mt-6 grid gap-6 lg:grid-cols-[1.6fr_1fr]">
        <Panel title="Visitors, day by day" note="Hover a bar for the day's numbers.">
          <Bars main="Visitors" inner="Downloads"
            bars={o.days.map((d) => ({
              day: d.day, main: d.visitors, inner: d.downloads,
              tip: [["Visitors", fmt(d.visitors)], ["Page views", fmt(d.views)], ["Downloads", fmt(d.downloads)], ["Checkouts", fmt(d.checkouts)], ["Paid", fmt(d.paid)]],
            }))} />
        </Panel>
        <Panel title="From a visit to a payment" note="Last 30 days.">
          <Funnel steps={[
            { label: "Visited the website", value: o.visitors.cur, color: "var(--lamp)" },
            { label: "Downloaded the app", value: o.downloads.cur, color: "var(--berry)" },
            { label: "Reached checkout", value: o.checkouts?.cur ?? null, color: "#4f7cf0" },
            { label: "Paid", value: o.paid?.cur ?? null, color: "#3fbf74" },
          ]} />
          <dl className="mt-6 grid grid-cols-2 gap-x-4 gap-y-1.5 border-t-2 border-dashed border-[#d8d5e6] pt-4 text-[14px]">
            <dt className="text-[#5a5870]">Subscribed now</dt>
            <dd className="text-right font-bold">{subs === null ? "–" : fmt(subs)}</dd>
            <dt className="text-[#5a5870]">Unlimited · Family</dt>
            <dd className="text-right font-bold">{o.active ? `${fmt(o.active.unlimited)} · ${fmt(o.active.family)}` : "–"}</dd>
            <dt className="text-[#5a5870]">Earned, previous 30 days</dt>
            <dd className="text-right font-bold">{o.revenue ? money(o.revenue.prev) : "–"}</dd>
          </dl>
        </Panel>
      </div>

      <div className="mt-6 grid gap-6 md:grid-cols-2">
        <Big href="/dashboard/affiliates" emoji="🤝" color="#ffe3a3" title="Affiliate program"
          text={<>Partners, their links, what they earned and what to pay. {o.partnerRevenue !== null && <b>{money(o.partnerRevenue)} through partners in 30 days.</b>}</>} />
        <Big href="/dashboard/spin" emoji="🎡" color="#ffc9d9" title="Cozy Spin Wheel"
          text={<>Who opened /spin, spun and bought. <b>{fmt(o.spins)} spins{o.spinBuys !== null && <>, {fmt(o.spinBuys)} bought</>} in 30 days.</b></>} />
      </div>
    </>
  );
}
