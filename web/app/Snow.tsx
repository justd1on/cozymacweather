"use client";
import { useEffect, useRef } from "react";

/** Soft snow falling over the whole page; it parts around the pointer, like in the app. */
export default function Snow() {
  const ref = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const canvas = ref.current!;
    const ctx = canvas.getContext("2d")!;
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let w = 0, h = 0, raf = 0;
    const mouse = { x: -999, y: -999 };
    type Flake = { x: number; y: number; r: number; v: number; p: number };
    let flakes: Flake[] = [];
    const resize = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      w = canvas.width = innerWidth * dpr; h = canvas.height = innerHeight * dpr;
      canvas.style.width = innerWidth + "px"; canvas.style.height = innerHeight + "px";
      const n = Math.round((innerWidth * innerHeight) / 9000);
      flakes = Array.from({ length: n }, () => ({ x: Math.random() * w, y: Math.random() * h, r: (0.6 + Math.random() * 2) * dpr, v: 0.3 + Math.random() * 0.9, p: Math.random() * 6.28 }));
    };
    const move = (e: PointerEvent) => { const d = Math.min(devicePixelRatio || 1, 2); mouse.x = e.clientX * d; mouse.y = e.clientY * d; };
    const tick = (t: number) => {
      ctx.clearRect(0, 0, w, h);
      ctx.fillStyle = "rgba(255,255,255,0.85)";
      for (const f of flakes) {
        f.y += f.v * (f.r * 0.6);
        f.x += Math.sin(t / 1600 + f.p) * 0.35 * f.r;
        const dx = f.x - mouse.x, dy = f.y - mouse.y, d = Math.hypot(dx, dy);
        if (d < 90) { f.x += (dx / d) * (90 - d) * 0.08; f.y += (dy / d) * (90 - d) * 0.04; }
        if (f.y > h + 5) { f.y = -5; f.x = Math.random() * w; }
        ctx.beginPath(); ctx.arc(f.x, f.y, f.r, 0, 6.283); ctx.fill();
      }
      raf = requestAnimationFrame(tick);
    };
    resize();
    addEventListener("resize", resize);
    addEventListener("pointermove", move);
    if (!reduce) raf = requestAnimationFrame(tick);
    return () => { cancelAnimationFrame(raf); removeEventListener("resize", resize); removeEventListener("pointermove", move); };
  }, []);
  return <canvas ref={ref} aria-hidden className="pointer-events-none fixed inset-0 z-30" />;
}
