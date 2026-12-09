"use client";
import { useEffect } from "react";
import { usePathname } from "next/navigation";

/** Tells /api/hit which page was opened (anonymous visit counting for the owner's dashboard; no cookies). */
export default function Track() {
  const path = usePathname();
  useEffect(() => {
    if (!path || /^\/(dashboard|partners|p\/)/.test(path)) return;
    const body = JSON.stringify({ path });
    try {
      if (!navigator.sendBeacon?.("/api/hit", new Blob([body], { type: "application/json" })))
        fetch("/api/hit", { method: "POST", body, keepalive: true, headers: { "Content-Type": "application/json" } }).catch(() => {});
    } catch {}
  }, [path]);
  return null;
}
