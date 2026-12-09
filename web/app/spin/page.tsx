import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import Snow from "../Snow";
import SpinGame from "./SpinGame";
import { slices } from "./prizes";
import { readSpin } from "./state";
import "./spin.css";

// The Instagram giveaway wheel. Open only through the secret ManyChat link (/unlock-cmw8492x?round=N), one spin per round.
export const metadata: Metadata = {
  title: "Spin the Snow Wheel — CozyMacWeather",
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
    <div className="card spin-locked fade-up d2 relative z-10 mx-auto mt-10 w-[calc(100%-2.5rem)] max-w-md p-7 text-center">
      <Image src="/art/santa-santa_ready.png" alt="" width={120} height={120} className="bob mx-auto -mt-20 w-24" />
      <h2 className="display mt-3 text-[2rem] font-extrabold leading-tight">Uh-oh, trying to bypass it? 👀</h2>
      <p className="mt-3 text-[16px] leading-relaxed text-[#3b3a52]">
        Nice try — it doesn&apos;t work like that! Comment on our latest Reel or DM us on Instagram to unlock your spin.
      </p>
      <a href={INSTAGRAM} className="btn mt-6">Open @cozymacweather</a>
    </div>
  );
}

export default async function SpinPage() {
  const state = await readSpin();
  return (
    <main className="spin-page relative overflow-x-clip pb-20">
      <Snow />
      <Garland />
      <header className="relative z-10 mx-auto flex max-w-xl flex-col items-center px-5 pt-14 text-center">
        <Link href="/" className="fade-up flex items-center gap-2">
          <Image src="/art/app-AppIcon.png" alt="" width={36} height={36} priority className="h-9 w-9 drop-shadow-lg" />
          <span className="display text-lg font-bold">CozyMacWeather</span>
        </Link>
        <h1 className="display fade-up d1 mt-5 text-[12vw] font-extrabold leading-[0.95] sm:text-6xl">
          Spin the<br /><span className="text-[var(--lamp)] drop-shadow-[0_4px_0_var(--ink)]">Snow Wheel</span>
        </h1>
        {state.round && (
          <p className="fade-up d2 mt-3 max-w-sm text-[15px] text-[var(--muted)] sm:text-base">
            Thanks for following along on Instagram! Give it a spin — there&apos;s a cozy deal on every slice.
          </p>
        )}
      </header>
      {state.round ? (
        <section className="fade-up d3 relative z-10 mt-8">
          <SpinGame key={state.round} round={state.round} slices={slices()} initial={state.won} used={state.used} />
        </section>
      ) : (
        <Locked />
      )}
    </main>
  );
}
