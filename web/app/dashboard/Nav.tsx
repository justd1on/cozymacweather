"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";

const LINKS = [
  { href: "/dashboard", label: "Overview" },
  { href: "/dashboard/affiliates", label: "Affiliates" },
  { href: "/dashboard/spin", label: "Cozy Spin Wheel" },
];

export default function Nav() {
  const path = usePathname();
  return (
    <nav className="flex flex-wrap gap-2">
      {LINKS.map((l) => {
        const on = l.href === "/dashboard" ? path === l.href : path.startsWith(l.href);
        return (
          <Link key={l.href} href={l.href} aria-current={on ? "page" : undefined}
            className={`rounded-full border-[2.5px] border-[var(--ink)] px-4 py-1.5 text-[14px] font-bold shadow-[0_3px_0_var(--ink)] transition-transform hover:-translate-y-0.5 ${on ? "bg-[var(--lamp)] text-[var(--ink)]" : "bg-white/90 text-[var(--ink)]"}`}>
            {l.label}
          </Link>
        );
      })}
    </nav>
  );
}
