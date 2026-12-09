import Link from "next/link";

// The dashboard's building blocks, drawn like the rest of the site: white cards, ink outlines, hard shadows.

export const fmt = (n: number) => n.toLocaleString("en-US");
export const money = (cents: number) =>
  `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;
export const pct = (part: number, whole: number) => (whole > 0 ? `${((part / whole) * 100).toFixed(part / whole < 0.1 ? 1 : 0)}%` : "–");

const shortDay = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

export function Delta({ cur, prev }: { cur: number; prev: number }) {
  if (!prev) return <span className="text-[12px] text-[#6b6880]">{cur ? "new this month" : "no data yet"}</span>;
  const change = ((cur - prev) / prev) * 100;
  if (Math.round(change) === 0) return <span className="rounded-full bg-[#eeecf5] px-2 py-0.5 text-[12px] font-bold text-[#5a5870]">same as previous 30 days</span>;
  const up = change > 0;
  return (
    <span className={`rounded-full px-2 py-0.5 text-[12px] font-bold ${up ? "bg-[#dff5e6] text-[#1d7a45]" : "bg-[#fde3e3] text-[#b42828]"}`}>
      {up ? "▲" : "▼"} {Math.abs(change).toFixed(0)}% <span className="font-normal opacity-80">vs previous 30 days</span>
    </span>
  );
}

export function Stat({ label, value, sub, cur, prev, accent = "var(--lamp)", missing }: {
  label: string; value: string; sub?: React.ReactNode; cur?: number; prev?: number; accent?: string; missing?: string;
}) {
  return (
    <div className="card relative flex flex-col gap-2 overflow-hidden p-5">
      <span aria-hidden className="absolute inset-x-0 top-0 h-2.5 border-b-[3px] border-[var(--ink)]" style={{ background: accent }} />
      <div className="mt-1 text-[12px] font-bold uppercase tracking-[0.08em] text-[#5a5870]">{label}</div>
      {missing ? (
        <div className="text-[13px] text-[#8a2c2c]">{missing}</div>
      ) : (
        <>
          <div className="display text-[2.6rem] font-extrabold leading-none">{value}</div>
          {sub && <div className="text-[13px] text-[#5a5870]">{sub}</div>}
          {cur !== undefined && prev !== undefined && <div className="mt-auto pt-1"><Delta cur={cur} prev={prev} /></div>}
        </>
      )}
    </div>
  );
}

export type Bar = { day: string; main: number; inner: number; tip: [string, string | number][] };

/** A 30-day bar chart: the big bar (e.g. visitors) with a smaller one inside it (e.g. downloads). */
export function Bars({ bars, main, inner, mainColor = "var(--lamp)", innerColor = "var(--berry)" }: {
  bars: Bar[]; main: string; inner: string; mainColor?: string; innerColor?: string;
}) {
  const max = Math.max(1, ...bars.map((b) => Math.max(b.main, b.inner)));
  const nice = max <= 5 ? max : Math.ceil(max / 5) * 5;
  const empty = bars.every((b) => !b.main && !b.inner);
  return (
    <div>
      <div className="mb-3 flex flex-wrap items-center gap-4 text-[13px] font-bold">
        <span className="flex items-center gap-1.5"><i className="inline-block size-3.5 rounded border-2 border-[var(--ink)]" style={{ background: mainColor }} />{main}</span>
        <span className="flex items-center gap-1.5"><i className="inline-block size-3.5 rounded border-2 border-[var(--ink)]" style={{ background: innerColor }} />{inner}</span>
      </div>
      <div className="relative flex">
        <div className="flex h-56 w-8 shrink-0 flex-col justify-between pr-2 text-right text-[11px] text-[#6b6880]">
          <span>{fmt(nice)}</span><span>{fmt(Math.round(nice / 2))}</span><span>0</span>
        </div>
        <div className="relative flex h-56 flex-1 items-end gap-px border-b-[3px] sm:gap-[3px] border-l-[3px] border-[var(--ink)] bg-[repeating-linear-gradient(to_top,transparent_0,transparent_calc(50%-1px),rgba(24,22,40,.08)_calc(50%-1px),rgba(24,22,40,.08)_50%)] px-1">
          {bars.map((b) => (
            <div key={b.day} className="group relative flex h-full flex-1 items-end justify-center">
              <div className="relative w-full rounded-t-[3px] border-[1.5px] border-b-0 sm:rounded-t-md sm:border-2 border-[var(--ink)] transition-[filter] group-hover:brightness-110"
                style={{ height: `${(b.main / nice) * 100}%`, minHeight: b.main ? 4 : 0, background: mainColor }}>
                {b.inner > 0 && (
                  <div className="absolute inset-x-[18%] bottom-0 rounded-t-sm border border-b-0 sm:inset-x-[22%] sm:border-2 border-[var(--ink)]"
                    style={{ height: `${Math.min(100, (b.inner / Math.max(b.main, 1)) * 100)}%`, minHeight: 4, background: innerColor }} />
                )}
              </div>
              {!b.main && b.inner > 0 && (
                <div className="absolute bottom-0 w-[56%] rounded-t-sm border-2 border-b-0 border-[var(--ink)]" style={{ height: `${(b.inner / nice) * 100}%`, minHeight: 4, background: innerColor }} />
              )}
              <div className="pointer-events-none absolute bottom-[calc(100%+8px)] left-1/2 z-10 hidden w-max -translate-x-1/2 rounded-xl border-[3px] border-[var(--ink)] bg-white px-3 py-2 text-[12px] shadow-[0_4px_0_var(--ink)] group-hover:block">
                <div className="display mb-1 text-[14px] font-bold">{shortDay(b.day)}</div>
                {b.tip.map(([k, v]) => <div key={k} className="flex justify-between gap-4"><span className="text-[#5a5870]">{k}</span><b>{v}</b></div>)}
              </div>
            </div>
          ))}
          {empty && (
            <div className="absolute inset-0 grid place-items-center text-center text-[14px] text-[#5a5870]">
              <p className="max-w-xs rounded-2xl border-2 border-dashed border-[#c9c6d8] bg-white/80 px-4 py-3">Nothing counted yet. The bars fill in day by day from the moment counting went live.</p>
            </div>
          )}
        </div>
      </div>
      <div className="ml-8 mt-1.5 flex justify-between px-1 text-[11px] text-[#6b6880]">
        {bars.map((b, i) => (i % 5 === 0 || i === bars.length - 1) && (
          <span key={b.day} className={i % 10 === 0 || i === bars.length - 1 ? "" : "hidden sm:inline"}>{shortDay(b.day)}</span>
        ))}
      </div>
    </div>
  );
}

export type Step = { label: string; value: number | null; note?: string; color: string };

/** Each step's bar is relative to the first; the % is how many of the step before made it this far. */
export function Funnel({ steps }: { steps: Step[] }) {
  const top = Math.max(1, steps[0]?.value ?? 0);
  return (
    <ol className="space-y-3">
      {steps.map((s, i) => {
        const before = i > 0 ? steps[i - 1].value : null;
        return (
          <li key={s.label} className="grid grid-cols-[1fr_auto] items-center gap-x-3 gap-y-1.5 sm:grid-cols-[minmax(8.5rem,11rem)_1fr_auto]">
            <div>
              <div className="text-[14px] font-bold leading-tight">{s.label}</div>
              {s.note && <div className="text-[12px] leading-tight text-[#6b6880]">{s.note}</div>}
            </div>
            <div className="order-last col-span-2 h-7 overflow-hidden rounded-full sm:order-none sm:col-span-1 sm:h-9 border-[3px] border-[var(--ink)] bg-[#f1eff8]">
              {s.value !== null && (
                <div className="h-full rounded-full border-r-[3px] border-[var(--ink)]" style={{ width: `${Math.max(s.value ? 3 : 0, (s.value / top) * 100)}%`, background: s.color }} />
              )}
            </div>
            <div className="w-28 text-right">
              <div className="display text-[1.5rem] font-extrabold leading-none">{s.value === null ? "–" : fmt(s.value)}</div>
              {i > 0 && s.value !== null && before !== null && before !== undefined && <div className="text-[11px] text-[#6b6880]">{pct(s.value, before)} of step before</div>}
            </div>
          </li>
        );
      })}
    </ol>
  );
}

export function Notices({ counting, errors }: { counting: boolean; errors: string[] }) {
  if (counting && !errors.length) return null;
  return (
    <div className="mb-6 space-y-2">
      {!counting && (
        <p className="rounded-2xl border-[3px] border-[var(--ink)] bg-[#fff6dc] px-4 py-3 text-[14px] font-bold text-[var(--ink)] shadow-[0_4px_0_var(--ink)]">
          The website&apos;s counters aren&apos;t connected (no Upstash Redis on this deployment), so visits, downloads and the wheel show 0.
        </p>
      )}
      {[...new Set(errors)].map((e) => (
        <p key={e} className="rounded-2xl border-[3px] border-[var(--ink)] bg-[#fde3e3] px-4 py-3 text-[14px] text-[#8a2c2c] shadow-[0_4px_0_var(--ink)]">{e}</p>
      ))}
    </div>
  );
}

export function Big({ href, title, text, emoji, color }: { href: string; title: string; text: React.ReactNode; emoji: string; color: string }) {
  return (
    <Link href={href} className="card group flex items-center gap-4 p-5 sm:gap-5 sm:p-6 transition-transform hover:-translate-y-1 hover:-rotate-[0.4deg]">
      <span aria-hidden className="grid size-12 shrink-0 sm:size-16 place-items-center rounded-2xl border-[3px] border-[var(--ink)] text-3xl shadow-[0_4px_0_var(--ink)]" style={{ background: color }}>{emoji}</span>
      <span className="min-w-0 flex-1">
        <span className="display block text-[1.35rem] font-extrabold leading-tight sm:text-[1.7rem]">{title}</span>
        <span className="block text-[14px] text-[#5a5870]">{text}</span>
      </span>
      <span aria-hidden className="display text-3xl transition-transform group-hover:translate-x-1">→</span>
    </Link>
  );
}

export function PageTitle({ kicker, title, children }: { kicker: string; title: string; children?: React.ReactNode }) {
  return (
    <header className="mb-8">
      <div className="text-[13px] font-bold uppercase tracking-[0.14em] text-[var(--lamp)]">{kicker}</div>
      <h1 className="display mt-1 text-5xl font-extrabold leading-[1.05] text-[var(--snow)]">{title}</h1>
      {children && <div className="mt-2 max-w-3xl text-[15px] text-[var(--muted)]">{children}</div>}
    </header>
  );
}

export function Panel({ title, note, children, className = "" }: { title: string; note?: React.ReactNode; children: React.ReactNode; className?: string }) {
  return (
    <section className={`card p-6 ${className}`}>
      <h2 className="display text-[1.6rem] font-extrabold leading-tight">{title}</h2>
      {note && <p className="mt-0.5 text-[13px] text-[#5a5870]">{note}</p>}
      <div className="mt-5">{children}</div>
    </section>
  );
}
