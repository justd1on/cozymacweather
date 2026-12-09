import type { Metadata } from "next";
import Link from "next/link";
import Nav from "./Nav";

// The owner's Developer Dashboard. The middleware asks for the name and password (PARTNERS_USER / PARTNERS_PASSWORD)
// before anything under /dashboard is served.
export const metadata: Metadata = { title: "Dashboard · CozyMacWeather", robots: { index: false, follow: false } };
export const dynamic = "force-dynamic";

export default function DashboardLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="min-h-svh">
      <div className="z-20 sm:sticky sm:top-0 border-b-[3px] border-[var(--ink)] bg-[var(--night)]/85 backdrop-blur">
        <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-3 px-5 py-3">
          <Link href="/dashboard" className="flex items-center gap-2.5">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src="/art/app-AppIcon.png" alt="" width={34} height={34} className="rounded-lg" />
            <span className="display text-[1.05rem] font-bold sm:text-[1.25rem] text-[var(--snow)]">CozyMacWeather <span className="text-[var(--lamp)]">Dashboard</span></span>
          </Link>
          <Nav />
        </div>
      </div>
      <main className="mx-auto max-w-6xl px-5 pb-20 pt-10">{children}</main>
    </div>
  );
}
