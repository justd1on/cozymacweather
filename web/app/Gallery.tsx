"use client";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { themes as allThemes } from "./themes";

// The themes that have a real screenshot of the app on a MacBook screen (public/shots/<id>-desk.jpg, menu bar cropped off).
const SHOWN = ["christmas", "newYear", "rain", "easter", "valentine", "halloween"];
const themes = allThemes.filter((t) => SHOWN.includes(t.id));

/** The themes on a Mac screen, sliding in from the left one after another; pick one below to stop on it. */
export default function Gallery() {
  const [i, setI] = useState(0);
  const prev = useRef<number | null>(null);
  const [auto, setAuto] = useState(true);
  useEffect(() => {
    if (!auto) return;
    const t = setInterval(() => go((k) => (k + 1) % themes.length), 4500);
    return () => clearInterval(t);
  }, [auto]);
  function go(next: (k: number) => number) {
    setI((k) => {
      const n = next(k);
      if (n !== k) prev.current = k;
      return n;
    });
  }
  const th = themes[i];
  return (
    <div className="mx-auto max-w-6xl">
      <div className="screen relative mx-auto aspect-[2940/1860] w-full overflow-hidden">
        {themes.map((t, k) => {
          // The one showing sits in place, the one before it slides off to the right, the rest wait on the left.
          const x = k === i ? "0%" : k === prev.current ? "100%" : "-100%";
          const moving = k === i || k === prev.current;
          return (
            <div key={t.id} className="absolute inset-0"
              style={{ transform: `translateX(${x})`, transition: moving ? "transform 900ms cubic-bezier(.65,0,.35,1)" : "none" }}>
              <Image src={`/shots/${t.id}-desk.jpg`} alt={`${t.name} theme on a Mac desktop`} fill
                sizes="(max-width: 1200px) 100vw, 1150px" priority={k < 2} className="object-cover" />
            </div>
          );
        })}
      </div>
      <div className="mt-8 flex flex-wrap justify-center gap-3">
        {themes.map((t, k) => (
          <button key={t.id} onClick={() => { go(() => k); setAuto(false); }}
            className={`chip ${k === i ? "chip-on" : ""}`} style={{ ["--accent" as string]: t.accent }}>
            <Image src={`/art/${t.sprite}.png`} alt="" width={28} height={28} className="h-7 w-7 object-contain" />
            {t.name}
          </button>
        ))}
      </div>
      <p key={th.id} className="fade-up mx-auto mt-6 max-w-2xl text-center text-lg text-[var(--muted)]">{th.line}</p>
    </div>
  );
}
