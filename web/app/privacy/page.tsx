import type { Metadata } from "next";
export const metadata: Metadata = { title: "Privacy — CozyMacWeather" };

export default function Privacy() {
  return (
    <main className="mx-auto max-w-2xl px-5 py-16 leading-relaxed">
      <h1 className="display text-4xl font-extrabold">Privacy</h1>
      <div className="card mt-8 space-y-4 p-7 text-[15px] text-[#3b3a52]">
        <p><b>The app collects nothing.</b> It has no analytics, no tracking and no account. Everything you set up stays on your Mac.</p>
        <p>To draw on top of your windows the app reads where windows, widgets, the Dock and desktop icons are on screen — only their positions and sizes, never what is inside them — and this never leaves your Mac.</p>
        <p><b>Unlimited.</b> If you subscribe, the app sends your license key to Polar (our payment provider) now and then to check the subscription is still active. Your name, email and payment details are handled by Polar under its privacy policy; we see your email and order so we can help you.</p>
        <p>This website uses no cookies and no trackers.</p>
        <p>Questions: <a className="underline" href="mailto:hello@cozymacweather.com">hello@cozymacweather.com</a></p>
      </div>
    </main>
  );
}
