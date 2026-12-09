"use client";
import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import type { Slice } from "./prizes";

/** The "?" next to the Family Pack: what it is, on hover, focus or a tap (phones have no hover). */
export function FamilyInfo({ label }: { label?: string }) {
  const [open, setOpen] = useState(false);
  const mouse = useRef(false); // a mouse opens it by hovering; a tap toggles it
  return (
    <span className="spin-info"
      onPointerEnter={(e) => { if (e.pointerType === "mouse") { mouse.current = true; setOpen(true); } }}
      onPointerLeave={(e) => { if (e.pointerType === "mouse") setOpen(false); }}>
      <button type="button" aria-expanded={open} aria-label="What is the Family Pack?"
        onPointerDown={(e) => { mouse.current = e.pointerType === "mouse"; }}
        onClick={() => setOpen((o) => (mouse.current ? true : !o))} onBlur={() => setOpen(false)}>
        {label && <span className="mr-1.5">{label}</span>}<span className="spin-q">?</span>
      </button>
      {open && (
        <span role="tooltip" className="spin-tip">
          <b>The Family Pack</b> is one key for up to <b>5 Macs</b> — share it with family and friends. Everything in Unlimited:
          all nine themes and every new one. After the free month it&apos;s $20/month, cancel anytime.
        </span>
      )}
    </span>
  );
}

/** Copy that also works in Instagram's in-app browser, where the Clipboard API is sometimes missing. */
async function copyText(text: string) {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    const area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.appendChild(area);
    area.select();
    area.setSelectionRange(0, text.length);
    let ok = false;
    try { ok = document.execCommand("copy"); } catch {}
    area.remove();
    return ok;
  }
}

export function CopyButton({ code, label = "Copy Code", className = "btn btn-ghost" }: { code: string; label?: string; className?: string }) {
  const [copied, setCopied] = useState(false);
  useEffect(() => {
    if (!copied) return;
    const t = setTimeout(() => setCopied(false), 2200);
    return () => clearTimeout(t);
  }, [copied]);
  return (
    <button type="button" className={className} onClick={async () => setCopied(await copyText(code))} aria-live="polite">
      {copied ? "Copied! ✓" : label}
    </button>
  );
}

/** The prize: code box, copy, and where to use it. Shared by the celebration and the "already spun" view. */
export function PrizeCard({ slice, code, children }: { slice: Slice; code: string; children?: React.ReactNode }) {
  return (
    <div className="card spin-prize w-full p-6 text-center sm:p-7">
      <p className="text-sm font-bold tracking-[0.18em] text-[#5a5870]">YOU WON</p>
      <h2 className="display mt-1 text-[2rem] font-extrabold leading-tight sm:text-4xl">
        {slice.title}
        {slice.plan === "family" && <> <FamilyInfo /></>}
      </h2>
      <div className="spin-code mt-5">
        <span className="text-xs font-bold tracking-[0.2em] text-[#5a5870]">YOUR CODE</span>
        <code className="display block select-all whitespace-nowrap text-[clamp(1.1rem,6.2vw,2.25rem)] font-extrabold tracking-wide">{code}</code>
      </div>
      <div className="mt-6 flex flex-col items-center gap-3">
        <a href="/spin/claim" className="btn">Claim my discount</a>
        <CopyButton code={code} />
      </div>
      <p className="mt-4 text-[13px] leading-snug text-[#5a5870]">
        The code is filled in for you at checkout. Right after paying you get your key and the download.
      </p>
      {children}
    </div>
  );
}

type Piece = { x: number; y: number; vx: number; vy: number; r: number; spin: number; a: number; size: number; color: string; flake: boolean; wobble: number };
const GOLD = ["#ffc85a", "#ffdf8a", "#f2a531", "#fff3c4"];
const ICE = ["#ffffff", "#bfe6ff", "#8fd3ff", "#e6f6ff"];

function flake(ctx: CanvasRenderingContext2D, size: number) {
  ctx.beginPath();
  for (let k = 0; k < 6; k++) {
    ctx.rotate(Math.PI / 3);
    ctx.moveTo(0, 0); ctx.lineTo(0, -size);
    ctx.moveTo(0, -size * 0.55); ctx.lineTo(size * 0.28, -size * 0.8);
    ctx.moveTo(0, -size * 0.55); ctx.lineTo(-size * 0.28, -size * 0.8);
  }
  ctx.stroke();
}

/** Golden and icy confetti with snowflakes: one burst from the middle and two from the sides, then it stops. */
function Confetti({ reduce }: { reduce: boolean }) {
  const ref = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const canvas = ref.current!;
    const ctx = canvas.getContext("2d")!;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = innerWidth, h = innerHeight;
    canvas.width = w * dpr; canvas.height = h * dpr;
    canvas.style.width = `${w}px`; canvas.style.height = `${h}px`;
    ctx.scale(dpr, dpr);
    const pieces: Piece[] = [];
    const burst = (x: number, y: number, count: number, angle: number, spread: number, speed: number) => {
      for (let i = 0; i < count; i++) {
        const a = angle + (Math.random() - 0.5) * spread, v = speed * (0.45 + Math.random() * 0.75);
        const isFlake = Math.random() < 0.22, palette = Math.random() < 0.55 ? GOLD : ICE;
        pieces.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v, r: Math.random() * 6.28, spin: (Math.random() - 0.5) * 14,
          a: 1, size: isFlake ? 6 + Math.random() * 7 : 5 + Math.random() * 6, color: isFlake ? "#ffffff" : palette[(Math.random() * palette.length) | 0],
          flake: isFlake, wobble: Math.random() * 6.28 });
      }
    };
    const scale = reduce ? 0.25 : 1;
    burst(w / 2, h * 0.42, Math.round(140 * scale), -Math.PI / 2, Math.PI * 1.1, Math.min(w, 700) * 1.5);
    burst(0, h * 0.75, Math.round(60 * scale), -Math.PI / 3, 0.7, Math.min(w, 700) * 1.6);
    burst(w, h * 0.75, Math.round(60 * scale), -Math.PI * 2 / 3, 0.7, Math.min(w, 700) * 1.6);

    let raf = 0, last = performance.now();
    const started = last;
    const tick = (now: number) => {
      const dt = Math.min(0.033, (now - last) / 1000);
      last = now;
      ctx.clearRect(0, 0, w, h);
      let alive = 0;
      for (const p of pieces) {
        p.vy += 900 * dt * (p.flake ? 0.35 : 1);
        p.vx *= 1 - 1.6 * dt; p.vy *= 1 - (p.flake ? 2.6 : 1.2) * dt;
        p.wobble += dt * 5;
        p.x += (p.vx + Math.sin(p.wobble) * 30) * dt; p.y += p.vy * dt; p.r += p.spin * dt;
        if (now - started > 3200) p.a -= dt * 0.8;
        if (p.y > h + 30 || p.a <= 0) continue;
        alive++;
        ctx.save();
        ctx.globalAlpha = Math.max(0, p.a);
        ctx.translate(p.x, p.y); ctx.rotate(p.r);
        if (p.flake) {
          ctx.strokeStyle = p.color; ctx.lineWidth = 1.6; ctx.lineCap = "round";
          ctx.shadowColor = "rgba(160,220,255,0.9)"; ctx.shadowBlur = 8;
          flake(ctx, p.size);
        } else {
          ctx.fillStyle = p.color;
          ctx.fillRect(-p.size / 2, -p.size * 0.3, p.size, p.size * 0.6 * Math.abs(Math.cos(p.wobble)) + 1);
        }
        ctx.restore();
      }
      if (alive) raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [reduce]);
  return <canvas ref={ref} aria-hidden className="pointer-events-none fixed inset-0" />;
}

/** The win: dimmed night, turning golden rays, confetti, and the prize card springing in. */
export default function Celebration({ slice, code, onClose }: { slice: Slice; code: string; onClose: () => void }) {
  const [reduce] = useState(() => typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    box.current?.querySelector<HTMLAnchorElement>("a.btn")?.focus({ preventScroll: true });
    const key = (e: KeyboardEvent) => { if (e.key === "Escape") onClose(); };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, [onClose]);
  // On <body>: an ancestor that was animated in (fade-up) would otherwise pin this "fixed" layer to itself.
  return createPortal(
    <div className="spin-celebrate fixed inset-0 z-50 flex overflow-y-auto px-4 py-10" role="dialog" aria-modal="true" aria-label={`You won ${slice.title}`}>
      <div className="spin-rays" aria-hidden />
      <div className="spin-glow" aria-hidden />
      <Confetti reduce={reduce} />
      <div ref={box} className="spin-pop relative m-auto w-full max-w-md">
        <button type="button" onClick={onClose} aria-label="Close" className="spin-close">×</button>
        <PrizeCard slice={slice} code={code}>
          <p className="mt-5 text-[13px] leading-snug text-[#5a5870]">Saved on this page — come back any time to see your code again.</p>
        </PrizeCard>
      </div>
    </div>,
    document.body,
  );
}
