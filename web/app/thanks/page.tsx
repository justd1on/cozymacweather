import type { Metadata } from "next";
import Image from "next/image";
import { licenseFor } from "./license";

export const metadata: Metadata = { title: "Welcome to Unlimited — CozyMacWeather", robots: { index: false } };
export const dynamic = "force-dynamic";

export default async function Thanks({ searchParams }: { searchParams: Promise<{ checkout_id?: string }> }) {
  const { checkout_id } = await searchParams;
  // (Polar may need a moment after payment to issue the key.)
  let key = checkout_id ? await licenseFor(checkout_id) : null;
  if (!key && checkout_id) { await new Promise((r) => setTimeout(r, 2500)); key = await licenseFor(checkout_id); }
  return (
    <main className="mx-auto flex min-h-screen max-w-2xl flex-col items-center justify-center px-5 py-16 text-center">
      <Image src="/art/santa-santa_ready.png" alt="" width={150} height={150} className="bob w-32" />
      <h1 className="display mt-6 text-5xl font-extrabold">Thank you!</h1>
      <p className="mt-4 text-lg text-[var(--muted)]">CozyMacWeather Unlimited is yours — every theme, and every new one.</p>
      {key ? (
        <div className="card mt-10 w-full p-7">
          <a href={`cozymacweather://activate?key=${encodeURIComponent(key)}`} className="btn">Unlock CozyMacWeather</a>
          <p className="mt-6 text-[15px] text-[#3b3a52]">If the app didn&apos;t open, paste this key in the Dashboard → Settings → License:</p>
          <code className="mt-3 block select-all break-all rounded-xl border-2 border-[var(--ink)] bg-[#fff6dc] p-3 text-lg">{key}</code>
        </div>
      ) : (
        <div className="card mt-10 w-full p-7 text-[15px] text-[#3b3a52]">
          <p>Your license key is in the receipt email from Polar (and in your Polar customer portal).</p>
          <p className="mt-3">Open CozyMacWeather → Dashboard → Settings → License, paste the key and press <b>Activate</b>.</p>
        </div>
      )}
      <p className="mt-8 text-sm text-[var(--muted)]">Haven&apos;t got the app yet? <a className="underline" href="/download">Download it here</a>.</p>
    </main>
  );
}
