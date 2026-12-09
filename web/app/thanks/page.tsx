import type { Metadata } from "next";
import Image from "next/image";
import { headers } from "next/headers";
import { licenseFor } from "./license";
import { CopyButton } from "../spin/Celebration";

export const metadata: Metadata = { title: "Welcome to Unlimited — CozyMacWeather", robots: { index: false } };
export const dynamic = "force-dynamic";

// After paying, Polar sends buyers here with ?checkout_id=… The giveaway's checkout links add &from=spin: those buyers
// are new and usually don't have the app yet, so the page leads with the download.
export default async function Thanks({ searchParams }: { searchParams: Promise<{ checkout_id?: string; from?: string }> }) {
  const { checkout_id, from } = await searchParams;
  const fromSpin = from === "spin";
  const phone = /iPhone|iPad|iPod|Android/i.test((await headers()).get("user-agent") ?? "");
  // (Polar may need a moment after payment to issue the key.)
  let key = checkout_id ? await licenseFor(checkout_id) : null;
  if (!key && checkout_id) { await new Promise((r) => setTimeout(r, 2500)); key = await licenseFor(checkout_id); }
  const unlock = key ? `cozymacweather://activate?key=${encodeURIComponent(key)}` : null;
  return (
    <main className="mx-auto flex min-h-screen max-w-2xl flex-col items-center justify-center px-5 py-16 text-center">
      <Image src="/art/santa-santa_ready.png" alt="" width={150} height={150} className="bob w-32" />
      <h1 className="display mt-6 text-5xl font-extrabold">Thank you!</h1>
      <p className="mt-4 text-lg text-[var(--muted)]">CozyMacWeather Unlimited is yours — every theme, and every new one.</p>
      {key && unlock && fromSpin ? (
        <div className="card mt-10 w-full p-7 text-left text-[15px] text-[#3b3a52]">
          <p className="text-sm font-bold tracking-[0.18em] text-[#5a5870]">YOUR LICENSE KEY</p>
          <code className="mt-2 block select-all break-all rounded-xl border-2 border-[var(--ink)] bg-[#fff6dc] p-3 text-lg text-[var(--ink)]">{key}</code>
          <div className="mt-3"><CopyButton code={key} label="Copy Key" /></div>
          {phone ? (
            <div className="mt-7 rounded-2xl border-2 border-dashed border-[var(--ink)] p-4">
              <p className="font-bold text-[var(--ink)]">CozyMacWeather runs on your Mac.</p>
              <p className="mt-1">Open <b>cozymacweather.com</b> on your Mac and click <b>Download</b>. Your key is also in the receipt email from Polar, so you can paste it there.</p>
            </div>
          ) : (
            <ol className="mt-7 space-y-5">
              <li>
                <b className="text-[var(--ink)]">1. Download the app</b>
                <div className="mt-3"><a href="/download" className="btn">Download for Mac</a></div>
              </li>
              <li><b className="text-[var(--ink)]">2. Install it:</b> open <b>CozyMacWeather.zip</b>, drag the app into <b>Applications</b> and open it. The first time, macOS asks you to allow it in System Settings → Privacy &amp; Security → <b>Open Anyway</b>.</li>
              <li>
                <b className="text-[var(--ink)]">3. Unlock it</b> — with the app open, click:
                <div className="mt-3"><a href={unlock} className="btn btn-ghost">Unlock CozyMacWeather</a></div>
                <p className="mt-2 text-sm">Or paste the key in the Dashboard → Settings → License.</p>
              </li>
            </ol>
          )}
        </div>
      ) : key && unlock ? (
        <div className="card mt-10 w-full p-7">
          <a href={unlock} className="btn">Unlock CozyMacWeather</a>
          <p className="mt-6 text-[15px] text-[#3b3a52]">If the app didn&apos;t open, paste this key in the Dashboard → Settings → License:</p>
          <code className="mt-3 block select-all break-all rounded-xl border-2 border-[var(--ink)] bg-[#fff6dc] p-3 text-lg">{key}</code>
        </div>
      ) : (
        <div className="card mt-10 w-full p-7 text-[15px] text-[#3b3a52]">
          <p>Your license key is in the receipt email from Polar (and in your Polar customer portal).</p>
          <p className="mt-3">Open CozyMacWeather → Dashboard → Settings → License, paste the key and press <b>Activate</b>.</p>
          {fromSpin && !phone && <a href="/download" className="btn mt-6">Download for Mac</a>}
        </div>
      )}
      {!fromSpin && <p className="mt-8 text-sm text-[var(--muted)]">Haven&apos;t got the app yet? <a className="underline" href="/download">Download it here</a>.</p>}
    </main>
  );
}
