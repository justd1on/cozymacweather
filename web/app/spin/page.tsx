import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import Snow from "../Snow";
import SpinGame from "./SpinGame";
import { PRIZES, slices } from "./prizes";
import { readSpin } from "./state";
import "./spin.css";

// The Cozy Spin Wheel, the Instagram giveaway. Open only through the secret ManyChat link (/unlock-cmw8492x?round=N), one spin per round.
export const metadata: Metadata = {
  title: "Cozy Spin Wheel — CozyMacWeather",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

const INSTAGRAM = "https://instagram.com/cozymacweather";
const LIGHTS = ["#ff5a5f", "#ffc85a", "#4fd17a", "#5aa8ff", "#ff7ad9"];

/** A string of fairy lights sagging across the top of the page. */
function Garland() {
  const bulbs = 15;
  return (
    <div className="spin-garland" aria-hidden>
      <svg viewBox="0 0 100 10" preserveAspectRatio="none"><path d="M0 1 Q 25 9 50 1 Q 75 9 100 1" /></svg>
      {Array.from({ length: bulbs }, (_, k) => {
        const x = 3 + (k * 94) / (bulbs - 1);
        const t = (x % 50) / 50;
        const y = 1 + 16 * t * (1 - t); // on the wire: each sag is the curve Q (25, 9) between (0, 1) and (50, 1)
        return <span key={k} className="spin-light" style={{ left: `${x}%`, top: `${y * 10}%`, ["--c" as string]: LIGHTS[k % LIGHTS.length], animationDelay: `${(k % 5) * -0.5}s` }} />;
      })}
    </div>
  );
}

function Locked() {
  return (
    <div className="card spin-locked fade-up d2 relative z-10 mt-16 w-full max-w-md p-7 text-center">
      <Image src="/art/santa-santa_ready.png" alt="" width={120} height={120} className="bob mx-auto -mt-20 w-24" />
      <h2 className="display mt-3 text-[2rem] font-extrabold leading-tight">Uh-oh, trying to bypass it? 👀</h2>
      <p className="mt-3 text-[16px] leading-relaxed text-[#3b3a52]">
        Nice try — it doesn&apos;t work like that! Comment on our latest Reel or DM us on Instagram to unlock your spin.
      </p>
      <a href={INSTAGRAM} className="btn mt-6">Open @cozymacweather</a>
    </div>
  );
}

function Intro({ unlocked }: { unlocked: boolean }) {
  return (
    <header className="flex flex-col items-center text-center lg:items-start lg:text-left">
      <Link href="/" className="fade-up flex items-center gap-2">
        <Image src="/art/app-AppIcon.png" alt="" width={36} height={36} priority className="h-9 w-9 drop-shadow-lg" />
        <span className="display text-lg font-bold">CozyMacWeather</span>
      </Link>
      <h1 className="display fade-up d1 mt-5 text-[12vw] font-extrabold leading-[0.95] sm:text-6xl lg:text-[clamp(2.75rem,4.8vw,4.75rem)]">
        Cozy<br /><span className="text-[var(--lamp)] drop-shadow-[0_4px_0_var(--ink)]">Spin Wheel</span>
      </h1>
      <p className="fade-up d2 mt-4 max-w-md text-[15px] leading-relaxed text-[var(--muted)] sm:text-lg">
        {unlocked
          ? "Thanks for following along on Instagram! Give it a spin — there's a cozy deal on every slice, up to a whole year of CozyMacWeather for free."
          : "Our Instagram giveaway: one spin for every Reel, a cozy deal on every slice."}
      </p>
    </header>
  );
}

const STEPS = [
  { art: "xmas-gift_red", title: "Spin", text: "One spin per Reel drop, and every slice wins something." },
  { art: "santa-santa_ready", title: "Claim", text: "Press Claim my discount: your discount is already applied at checkout." },
  { art: "app-AppIcon", title: "Download & unlock", text: "Your key appears right after paying. Download the app on your Mac and unlock it with one click." },
];

const QUESTIONS = [
  { q: "How long does my discount last?", a: "Every percentage comes off each monthly payment for a whole year, then it's the regular $10/month. A free month or a free Family Pack month is your first month; the free year is twelve months." },
  { q: "Do I need a Mac?", a: "CozyMacWeather runs on any Mac with macOS 14 or later. You can claim your prize on your phone — your key is also in the receipt email, ready for when you're at your Mac." },
  { q: "Can I spin again?", a: "Each Reel drop unlocks one spin. Watch @cozymacweather for the next one." },
  { q: "Can I cancel?", a: "Anytime, in one click. You keep Unlimited until the end of the month you've paid for." },
];

function Details({ prizes }: { prizes: { id: string; title: string; color: string; candy?: boolean; tag?: string }[] }) {
  return (
    <div className="space-y-16">
      <section>
        <h2 className="display text-center text-3xl font-extrabold lg:text-left">How it works</h2>
        <ol className="mt-6 grid gap-4">
          {STEPS.map((s, k) => (
            <li key={s.title} className="card flex items-center gap-4 p-4 text-left">
              <Image src={`/art/${s.art}.png`} alt="" width={64} height={64} className="h-14 w-14 shrink-0 object-contain" />
              <div>
                <p className="display text-xl font-bold">{k + 1}. {s.title}</p>
                <p className="mt-0.5 text-[15px] leading-snug text-[#3b3a52]">{s.text}</p>
              </div>
            </li>
          ))}
        </ol>
      </section>

      <section>
        <h2 className="display text-center text-3xl font-extrabold lg:text-left">What&apos;s on the wheel</h2>
        <ul className="mt-6 grid gap-2.5 sm:grid-cols-2">
          {prizes.map((p) => (
            <li key={p.id} className="spin-chip">
              <span className={`spin-dot ${p.candy ? "spin-dot-candy" : ""}`} style={{ background: p.candy ? undefined : p.color }} />
              <span className="flex-1">{p.title}</span>
              {p.tag && <span className="spin-tag">{p.tag}</span>}
            </li>
          ))}
        </ul>
        <p className="mt-3 text-center text-sm text-[var(--muted)] lg:text-left">Discounts are for CozyMacWeather Unlimited, the Family Pack prize for the Family Pack (one key for up to 5 Macs).</p>
      </section>

      <section>
        <h2 className="display text-center text-3xl font-extrabold lg:text-left">Good to know</h2>
        <div className="mt-6 space-y-3">
          {QUESTIONS.map((f) => (
            <details key={f.q} className="card group p-5 text-left">
              <summary className="cursor-pointer list-none text-lg font-bold">{f.q}<span className="float-right transition group-open:rotate-45">+</span></summary>
              <p className="mt-3 text-[15px] leading-relaxed text-[#3b3a52]">{f.a}</p>
            </details>
          ))}
        </div>
      </section>

      <footer className="flex flex-wrap justify-center gap-6 border-t border-white/10 pt-8 text-sm text-[var(--muted)] lg:justify-start">
        <Link href="/">cozymacweather.com</Link><a href="/terms">Terms</a><a href="/privacy">Privacy</a><a href="mailto:info@cozymacweather.com">Contact</a>
      </footer>
    </div>
  );
}

export default async function SpinPage() {
  const state = await readSpin();
  const most = PRIZES.reduce((a, b) => (b.weight > a.weight ? b : a)), rarest = PRIZES.reduce((a, b) => (b.weight < a.weight ? b : a));
  // The list under the wheel: the most common first, then the big ones down to the small ones.
  const order = (id: string) => (id === most.id ? 0 : id === "year" ? 1 : id === "month" ? 2 : 3);
  const prizes = slices()
    .map((p) => ({ ...p, tag: p.id === most.id ? "Most common" : p.id === rarest.id ? "Rarest" : undefined }))
    .sort((a, b) => order(a.id) - order(b.id) || parseInt(b.big) - parseInt(a.big));
  return (
    <main className="spin-page relative overflow-x-clip">
      <Snow />
      <Garland />
      <SpinGame key={state.round ?? "locked"} round={state.round} slices={slices()} initial={state.won} used={state.used}
        intro={<Intro unlocked={!!state.round} />} details={<Details prizes={prizes} />} lockedCard={<Locked />} />
    </main>
  );
}
