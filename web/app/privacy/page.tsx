import type { Metadata } from "next";
export const metadata: Metadata = { title: "Privacy — CozyMacWeather" };

export default function Privacy() {
  return (
    <main className="mx-auto max-w-2xl px-5 py-16 leading-relaxed">
      <h1 className="display text-4xl font-extrabold">Privacy</h1>
      <div className="card mt-8 space-y-4 p-7 text-[15px] text-[#3b3a52]">
        <p><b>The app collects nothing.</b> It has no analytics, no tracking and no account. Everything you set up stays on your Mac.</p>
        <p>To draw on top of your windows the app reads where windows, widgets, the Dock and desktop icons are on screen — only their positions and sizes, never what is inside them — and this never leaves your Mac. Screen recording is used only while you make a Cozy TV video: it films just the scene (the wallpaper, desktop widgets and what the app draws), and the video is saved on your Mac.</p>
        <p><b>Unlimited.</b> If you subscribe, the app sends your license key to Polar (our payment provider) now and then to check the subscription is still active. Your name, email and payment details are handled by Polar under its privacy policy; we see your email and order so we can help you.</p>
        <p>This website has no ads and no advertising trackers. It counts visits and downloads anonymously, without cookies: with Vercel Web Analytics, and with its own simple counter that keeps only daily totals (your IP address and browser are mixed into a one-way code that changes every day and is never stored on its own). If you arrive through a partner&apos;s link, one small cookie remembers that partner for 60 days so they get credit if you buy — nothing else is stored.</p>
        <p>Questions: <a className="underline" href="mailto:info@cozymacweather.com">info@cozymacweather.com</a></p>
      </div>
    </main>
  );
}
