import { spin } from "../data";
import { Bars, Funnel, Notices, PageTitle, Panel, Stat, fmt, money, pct } from "../ui";

// The Instagram giveaway (/spin): who came, who spun, who claimed and who paid. Test rounds are left out.

export default async function SpinDashboard() {
  const s = await spin();
  const won = s.prizes.reduce((n, p) => n + p.won, 0);

  return (
    <>
      <PageTitle kicker="Instagram giveaway" title="Cozy Spin Wheel">
        Counted since the counters went live (last 90 days). Purchases come from Polar: checkouts opened with &ldquo;Claim my
        discount&rdquo; carry the wheel&apos;s round and prize.
      </PageTitle>
      <Notices counting={s.counting} errors={s.errors} />

      <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-4">
        <Stat label="Opened /spin" value={fmt(s.opened)} sub={<>{fmt(s.locked)} more saw it locked</>} />
        <Stat label="Spun the wheel" value={fmt(s.spins)} accent="#e0457b" sub={<>{pct(s.spins, s.opened)} of those who opened it</>} />
        <Stat label="Bought through the wheel" value={fmt(s.bought ?? 0)} accent="#3fbf74"
          missing={s.bought === null ? "Polar orders can't be read." : undefined}
          sub={<>{pct(s.bought ?? 0, s.spins)} of spins · {fmt(s.stillSubscribed ?? 0)} still subscribed</>} />
        <Stat label="Earned through the wheel" value={money(s.revenue ?? 0)} accent="#4f7cf0"
          missing={s.revenue === null ? "Polar orders can't be read." : undefined}
          sub="after discounts, without tax" />
      </div>

      <div className="mt-6 grid gap-6 lg:grid-cols-[1fr_1.4fr]">
        <Panel title="From the link to a purchase">
          <Funnel steps={[
            { label: "Opened the secret link", note: "from ManyChat", value: s.unlocks, color: "var(--lamp)" },
            { label: "Opened /spin", note: "with a spin ready", value: s.opened, color: "#ffd98a" },
            { label: "Spun", value: s.spins, color: "#e0457b" },
            { label: "Claim my discount", value: s.claims, color: "#ff8fb0" },
            { label: "Checkout opened", value: s.checkouts, color: "#4f7cf0" },
            { label: "Bought", value: s.bought, color: "#3fbf74" },
          ]} />
        </Panel>
        <Panel title="Last 30 days" note="Hover a bar for the day.">
          <Bars main="Opened /spin" inner="Spins" mainColor="#ffd98a" innerColor="#e0457b"
            bars={s.days.map((d) => ({ day: d.day, main: d.opened, inner: d.spins, tip: [["Opened /spin", fmt(d.opened)], ["Spins", fmt(d.spins)]] }))} />
        </Panel>
      </div>

      <Panel className="mt-6" title="Prizes" note="How often each prize should come up, how often it did, who bought with it, and how many uses its Polar code has left.">
        <div className="overflow-x-auto">
          <table className="w-full min-w-[640px] text-[14px]">
            <thead>
              <tr className="border-b-[3px] border-[var(--ink)] text-left text-[12px] uppercase tracking-wide text-[#5a5870]">
                <th className="py-2 pr-3">Prize</th>
                <th className="py-2 pr-3 text-right">Odds</th>
                <th className="py-2 pr-3 text-right">Won</th>
                <th className="py-2 pr-3 text-right">Bought</th>
                <th className="py-2 pl-3">Code used</th>
              </tr>
            </thead>
            <tbody>
              {s.prizes.map((p) => {
                const full = p.max !== null && p.used !== null && p.used >= p.max;
                return (
                  <tr key={p.id} className="border-b border-[#e6e3f0] last:border-0">
                    <td className="py-2.5 pr-3">
                      <span className="flex items-center gap-2.5">
                        <i className="inline-block size-4 shrink-0 rounded-full border-2 border-[var(--ink)]" style={{ background: p.color }} />
                        <span className="font-bold">{p.title}</span>
                      </span>
                    </td>
                    <td className="py-2.5 pr-3 text-right text-[#5a5870]">{p.odds < 1 ? p.odds.toFixed(1) : p.odds.toFixed(p.odds % 1 ? 1 : 0)}%</td>
                    <td className="py-2.5 pr-3 text-right"><b>{fmt(p.won)}</b> <span className="text-[12px] text-[#6b6880]">{won ? pct(p.won, won) : ""}</span></td>
                    <td className="py-2.5 pr-3 text-right font-bold">{fmt(p.bought)}</td>
                    <td className="py-2.5 pl-3">
                      {!p.hasCode ? <span className="text-[#b42828]">no code set, never comes up</span>
                        : p.used === null ? <span className="text-[#6b6880]">–</span>
                        : (
                          <span className="flex items-center gap-2">
                            <span className="h-2.5 w-24 overflow-hidden rounded-full border-2 border-[var(--ink)] bg-[#f1eff8]">
                              <span className="block h-full" style={{ width: p.max ? `${Math.min(100, (p.used / p.max) * 100)}%` : "0%", background: full ? "#e8484a" : "#3fbf74" }} />
                            </span>
                            <span className={full ? "font-bold text-[#b42828]" : ""}>{fmt(p.used)}{p.max !== null ? ` / ${fmt(p.max)}` : " (no limit)"}{full ? " · used up" : ""}</span>
                          </span>
                        )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </Panel>

      <Panel className="mt-6" title="Rounds" note="Each giveaway round (the ?round= in the secret link). Test rounds are hidden.">
        {s.rounds.length === 0 ? (
          <p className="text-[14px] text-[#5a5870]">No rounds yet. They appear here once someone opens a secret link.</p>
        ) : (
          <ul className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {s.rounds.map((r) => (
              <li key={r.round} className="flex items-center justify-between rounded-2xl border-[3px] border-[var(--ink)] bg-[#fbfaff] px-4 py-3">
                <span className="display text-[1.2rem] font-bold">{r.round}</span>
                <span className="text-right text-[13px]"><b>{fmt(r.spins)}</b> spins · <b>{fmt(r.bought)}</b> bought</span>
              </li>
            ))}
          </ul>
        )}
      </Panel>
    </>
  );
}
