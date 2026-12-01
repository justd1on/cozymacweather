"use client";
import Image from "next/image";
import { useEffect, useState } from "react";
import { themes } from "./themes";

/** The themes on a Mac screen: pick one below, or let them change by themselves. */
export default function Gallery() {
  const [i, setI] = useState(0);
  const [auto, setAuto] = useState(true);
  useEffect(() => {
    if (!auto) return;
    const t = setInterval(() => setI((k) => (k + 1) % themes.length), 4200);
    return () => clearInterval(t);
  }, [auto]);
  const th = themes[i];
  return (
    <div className="mx-auto max-w-6xl">
      <div className="screen relative mx-auto aspect-[1600/1041] w-full overflow-hidden">
        {themes.map((t, k) => (
          <Image key={t.id} src={`/shots/${t.id}.jpg`} alt={`${t.name} on a Mac desktop`} fill sizes="(max-width: 1200px) 100vw, 1150px"
            priority={k < 2} className={`object-cover transition-opacity duration-700 ${k === i ? "opacity-100 kenburns" : "opacity-0"}`} />
        ))}
        <div className="absolute inset-x-0 top-0 flex h-7 items-center gap-3 bg-black/35 px-4 text-[11px] font-medium text-white/85 backdrop-blur-md">
          <span></span><span className="font-semibold">Finder</span><span>File</span><span>Edit</span><span>View</span>
          <span className="ml-auto">{th.name}</span>
        </div>
      </div>
      <div className="mt-8 flex flex-wrap justify-center gap-3">
        {themes.map((t, k) => (
          <button key={t.id} onClick={() => { setI(k); setAuto(false); }}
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
