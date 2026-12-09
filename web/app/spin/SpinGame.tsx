"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import Image from "next/image";
import type { Slice } from "./prizes";
import { spin, type SpinResult } from "./actions";
import { PEGS_PER_SLICE, drawWheel, restAngle } from "./wheelArt";
import Celebration, { FamilyInfo, PrizeCard } from "./Celebration";

type Won = { index: number; code: string };
type Phase = "ready" | "spinning" | "won" | "done" | "used" | "locked";

const INSTAGRAM = "https://instagram.com/cozymacweather";

/** The snow on the frame's top, as a lumpy cap with drips (in the frame's 0–100 box). */
const SNOW_CAP = (() => {
  const point = (deg: number, r: number) => {
    const a = (deg * Math.PI) / 180;
    return `${(50 + r * Math.sin(a)).toFixed(2)} ${(50 - r * Math.cos(a)).toFixed(2)}`;
  };
  let d = `M ${point(-58, 50)}`;
  for (let a = -56; a <= 58; a += 4) d += ` L ${point(a, 50.9)}`;
  for (let a = 58; a >= -58; a -= 2) {
    const drip = Math.max(0, Math.sin((a + 8) * 0.16)) ** 8 * 3.4 + Math.max(0, Math.sin((a - 20) * 0.23)) ** 10 * 2.2;
    const edge = Math.min(1, (58 - Math.abs(a)) / 12);
    d += ` L ${point(a, 50 - (3.6 + drip) * edge)}`;
  }
  return `${d} Z`;
})();

const BULBS = ["#ff5a5f", "#ffc85a", "#4fd17a", "#5aa8ff", "#ff7ad9"];

function save(round: string, won: Won) {
  try {
    localStorage.setItem("cmw_spun", round);
    localStorage.setItem(`cmw_prize_${round}`, JSON.stringify(won));
  } catch {}
}

type Props = {
  round: string | null; // null: no unlock cookie (the wheel shows, locked, beside the "trying to bypass it?" card)
  slices: Slice[];
  initial: Won | null;
  used: boolean;
  intro: React.ReactNode; // the title and words above the button (left column)
  details: React.ReactNode; // how it works, the prizes, questions (left column, below)
  lockedCard?: React.ReactNode;
};

/** The whole giveaway: on wide screens the words scroll on the left while the big wheel stays put on the right;
 * on phones everything is one column with the wheel under the title. */
export default function SpinGame({ round, slices, initial, used, intro, details, lockedCard }: Props) {
  const count = slices.length;
  const [phase, setPhase] = useState<Phase>(!round ? "locked" : initial ? "done" : used ? "used" : "ready");
  const [won, setWon] = useState<Won | null>(initial);
  const [fresh, setFresh] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [pulse, setPulse] = useState(false);

  const canvas = useRef<HTMLCanvasElement>(null);
  const pointer = useRef<HTMLDivElement>(null);
  const holder = useRef<HTMLDivElement>(null);
  const [startAngle] = useState(() => (initial ? restAngle(initial.index, count) : 0));
  const motion = useRef({ angle: startAngle, flap: 0, flapV: 0, raf: 0 });

  const place = useCallback(() => {
    const m = motion.current;
    if (canvas.current) canvas.current.style.transform = `rotate(${m.angle}deg)`;
    if (pointer.current) pointer.current.style.transform = `translateX(-50%) rotate(${m.flap}deg)`;
  }, []);

  // Paint the wheel at the screen's resolution, again once the lettering font has arrived and on resize.
  useEffect(() => {
    const el = canvas.current!, box = holder.current!;
    const family = getComputedStyle(document.body).getPropertyValue("--font-display").trim() || "cursive";
    const paint = () => {
      const css = box.clientWidth;
      if (!css) return;
      const px = Math.round(css * Math.min(window.devicePixelRatio || 1, 3));
      if (el.width !== px) { el.width = px; el.height = px; }
      drawWheel(el.getContext("2d")!, px, slices, family);
    };
    paint();
    document.fonts?.load(`800 40px ${family}`).then(paint, () => {});
    const watch = new ResizeObserver(paint);
    watch.observe(box);
    place();
    return () => watch.disconnect();
  }, [slices, place]);

  // A spin from an earlier visit that this browser remembers (the cookies may be gone). Read after the first render,
  // so the page the server sent and the first page in the browser are the same (no hydration mismatch).
  useEffect(() => {
    if (!round) return;
    if (initial) { save(round, initial); return; }
    try {
      if (localStorage.getItem("cmw_spun") !== round) return;
      const saved = JSON.parse(localStorage.getItem(`cmw_prize_${round}`) ?? "null") as Won | null;
      if (saved && Number.isInteger(saved.index) && saved.index >= 0 && saved.index < count && typeof saved.code === "string") {
        setWon(saved);
        setPhase("done");
        motion.current.angle = restAngle(saved.index, count);
        place();
      } else setPhase("used");
    } catch {}
  }, [initial, round, count, place]);

  useEffect(() => () => cancelAnimationFrame(motion.current.raf), []);

  const start = useCallback(() => {
    if (phase !== "ready") return;
    setPhase("spinning");
    setError(null);
    const m = motion.current;
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const from = m.angle;
    const pegStep = 360 / (count * PEGS_PER_SLICE);
    let outcome: SpinResult | "error" | null = null;
    spin().then((r) => { outcome = r; }, () => { outcome = "error"; });

    const began = performance.now();
    let last = began;
    let main: { start: number; from: number; to: number; duration: number } | null = null;
    let landed = 0;
    let back: { start: number; from: number } | null = null;

    const stop = (message: string) => {
      setError(message);
      back = { start: performance.now(), from: m.angle };
    };

    const frame = (now: number) => {
      const dt = Math.min(0.05, (now - last) / 1000) || 1 / 60;
      last = now;
      const before = m.angle;

      if (back) {
        // Something went wrong: settle back where it started.
        const p = Math.min(1, (now - back.start) / 400);
        m.angle = back.from + (from - back.from) * (1 - (1 - p) ** 3);
        if (p >= 1) { back = null; landed = now; setPhase((ph) => (ph === "spinning" ? "ready" : ph)); }
      } else if (!main && !landed) {
        // Wind-up: a little pull back while the server picks the prize.
        const p = Math.min(1, (now - began) / 380);
        m.angle = from - 14 * Math.sin((p * Math.PI) / 2);
        if (p >= 1 && outcome) {
          const r = outcome as SpinResult | "error";
          if (r === "error") stop("Couldn't reach the wheel. Check your connection and try again.");
          else if (!r.ok && r.reason === "locked") { stop(""); window.location.reload(); }
          else if (!r.ok && r.reason === "empty") stop("The wheel is taking a little break — please try again later.");
          else if (!r.ok) { stop(""); setPhase("used"); }
          else {
            const step = 360 / count;
            const jitter = (Math.random() - 0.5) * step * 0.72;
            const rest = restAngle(r.index, count, jitter);
            const turns = reduce ? 1 : 7;
            const to = m.angle + ((rest - (((m.angle % 360) + 360) % 360) + 360) % 360) + 360 * turns;
            main = { start: now, from: m.angle, to, duration: reduce ? 1600 : 7400 };
            setWon({ index: r.index, code: r.code });
            if (round) save(round, { index: r.index, code: r.code });
          }
        }
      } else if (main) {
        // A fast burst, then a long, slow crawl onto the slice.
        const p = Math.min(1, (now - main.start) / main.duration);
        m.angle = main.from + (main.to - main.from) * (1 - (1 - p) ** 4.6);
        if (p >= 1) {
          main = null;
          landed = now;
          m.flapV += 160; // the pointer bounces on the final peg
          setPulse(true);
          setFresh(true);
          setTimeout(() => setPulse(false), 700);
          setTimeout(() => setPhase("won"), 750);
        }
      }

      // The flapper: knocked aside by each peg that passes, then springing back.
      const speed = (m.angle - before) / dt;
      if (Math.floor(m.angle / pegStep) !== Math.floor(before / pegStep) && speed > 0) {
        const kick = -Math.min(28, 9 + speed / 70);
        if (m.flap > kick) { m.flap = kick; m.flapV = 0; }
      }
      m.flapV += (-700 * m.flap - 16 * m.flapV) * dt;
      m.flap += m.flapV * dt;
      place();

      const settled = Math.abs(m.flap) < 0.05 && Math.abs(m.flapV) < 0.5;
      if (!(landed && settled && !main && !back)) m.raf = requestAnimationFrame(frame);
      else { m.flap = 0; m.flapV = 0; place(); }
    };
    cancelAnimationFrame(m.raf);
    m.raf = requestAnimationFrame(frame);
  }, [phase, count, round, place]);

  const prize = won ? slices[won.index] : null;
  const ready = phase === "ready";
  const close = useCallback(() => setPhase("done"), []);

  return (
    <div className="spin-layout">
      <div className="spin-intro">{intro}</div>
      <div className="spin-wheelcol">
      <div className={`spin-stage relative mx-auto ${pulse ? "spin-pulse" : ""} ${phase === "locked" ? "spin-locked-wheel" : ""}`}>
        <div className="spin-post" aria-hidden />
        <div className="spin-mound" aria-hidden />
        <Image src="/art/xmas-gift_red.png" alt="" width={90} height={90} className="spin-gift" aria-hidden />
        <div className="spin-frame">
          {Array.from({ length: 18 }, (_, k) => {
            const a = (k / 18) * Math.PI * 2;
            return (
              <span key={k} className="spin-bulb" aria-hidden
                style={{ left: `${(50 + 46.4 * Math.sin(a)).toFixed(3)}%`, top: `${(50 - 46.4 * Math.cos(a)).toFixed(3)}%`, ["--c" as string]: BULBS[k % BULBS.length], animationDelay: `${(k % 4) * -0.45}s` }} />
            );
          })}
          <div ref={holder} className="spin-wheel">
            <canvas ref={canvas} className="spin-canvas" role="img" aria-label={`Prize wheel: ${slices.map((s) => s.title).join(", ")}`}
              style={{ transform: `rotate(${startAngle}deg)` }} />
            <div className="spin-shine" aria-hidden />
          </div>
          <svg className="spin-snowcap" viewBox="0 0 100 100" aria-hidden><path d={SNOW_CAP} /></svg>
          <button type="button" className="spin-hub display" onClick={start} disabled={!ready} aria-label={phase === "locked" ? "The wheel is locked" : "Spin the wheel"}>
            {phase === "locked" ? "🔒" : phase === "done" || phase === "used" ? "✓" : "SPIN"}
          </button>
          <div ref={pointer} className="spin-pointer" aria-hidden>
            <svg viewBox="0 0 60 84">
              <path d="M30 80 C22 62 10 46 10 30 a20 20 0 0 1 40 0 c0 16 -12 32 -20 50 Z" fill="#e8484a" stroke="#181628" strokeWidth="4" strokeLinejoin="round" />
              <path d="M19 28 a12 12 0 0 1 9 -12" fill="none" stroke="#ffffff" strokeOpacity=".7" strokeWidth="4" strokeLinecap="round" />
              <circle cx="30" cy="27" r="8" fill="#ffc85a" stroke="#181628" strokeWidth="3.5" />
              <path d="M14 14 q4 -10 16 -10 q12 0 16 10 q-4 4 -8 1 q-4 4 -8 0 q-4 4 -8 0 q-4 3 -8 -1 Z" fill="#f4f7ff" stroke="#181628" strokeWidth="3" strokeLinejoin="round" />
            </svg>
          </div>
        </div>
      </div>
      </div>

      <div className="spin-controls">
        {phase === "locked" && lockedCard}
        {(ready || phase === "spinning") && (
          <>
            <button type="button" className="btn spin-go" onClick={start} disabled={!ready}>
              {ready ? "Spin the wheel!" : "Spinning…"}
            </button>
            <p className="mt-4 text-sm text-[var(--muted)]">One spin per drop · every slice wins</p>
            <div className="mt-3 text-sm font-semibold text-[var(--snow)]"><FamilyInfo label="What's the Family Pack?" /></div>
          </>
        )}
        {error && <p className="mt-4 rounded-2xl border-2 border-[var(--ink)] bg-[#ffe9ef] px-4 py-2 text-sm font-semibold text-[var(--ink)]">{error}</p>}
        {phase === "done" && prize && won && (
          <PrizeCard slice={prize} code={won.code}>
            {!fresh && (
              <p className="mt-5 text-[15px] leading-snug text-[#3b3a52]">
                You already used your spin for this drop! ❄️ Watch out for our next Reel on{" "}
                <a href={INSTAGRAM} className="font-bold underline underline-offset-2">@cozymacweather</a> to unlock another spin.
              </p>
            )}
            {fresh && <p className="mt-5 text-[13px] leading-snug text-[#5a5870]">Saved on this page — come back any time to see your code again.</p>}
          </PrizeCard>
        )}
        {phase === "used" && (
          <div className="card w-full p-6 text-[15px] leading-snug">
            You already used your spin for this drop! ❄️ Watch out for our next Reel on{" "}
            <a href={INSTAGRAM} className="font-bold underline underline-offset-2">@cozymacweather</a> to unlock another spin.
          </div>
        )}
      </div>

      <div className="spin-details">{details}</div>

      {phase === "won" && prize && won && <Celebration slice={prize} code={won.code} onClose={close} />}
    </div>
  );
}
