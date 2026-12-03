import Image from "next/image";
import Snow from "./Snow";
import Gallery from "./Gallery";

const features = [
  { art: "world-house", title: "It lives on your desktop", text: "Cottages, trees and people stand on your Dock, on top of your windows and widgets — and ride along when you move them. Windows in front hide them, just like real things." },
  { art: "npcs_props-man_shovel_0", title: "People with a life", text: "They walk about, shovel the snow off your windows, pop into their houses and wave from the window, chat when they meet. Pick one up and drop them — they'll grumble." },
  { art: "world-island", title: "Build your own scene", text: "Theme Studio turns your desktop into a canvas: drag houses, islands, lights and characters wherever you like and save the scene." },
  { art: "santa-santa_ready", title: "Little surprises", text: "Santa lands on a roof and dives down the chimney. Zeus throws lightning at your widgets. A leprechaun jigs past. Click things — most of them do something." },
];

const faq = [
  { q: "Does it slow my Mac down?", a: "No. The weather is drawn on the graphics chip with Metal, it pauses when nothing can be seen (a full-screen app, the screen asleep) and it drops to a lower frame rate in Low Power Mode." },
  { q: "Will it get in the way of my work?", a: "Clicks go straight through to your windows; only the things you can play with (a toy, a person, a present) take the mouse. You can pause it from the menu bar or with ⌃⌥⌘L." },
  { q: "Which Macs does it run on?", a: "Any Mac with macOS 14 Sonoma or later, Apple silicon or Intel, with one display or several." },
  { q: "Can I share my key?", a: "An Unlimited key is for your own Macs. The Family Pack key works on up to 5 Macs at once — give it to your family or friends. Moving to a new Mac? Choose Remove License in Settings on the old one, or free it up in your Polar account." },
  { q: "Is my desktop wallpaper changed?", a: "Each theme puts up its own wallpaper while it's on, and your own comes back when you quit." },
];

export default function Home() {
  return (
    <main className="relative overflow-x-clip">
      <Snow />

      {/* Hero: just the app and the download */}
      <section className="relative z-10 mx-auto flex max-w-6xl flex-col items-center px-5 pt-10 text-center sm:pt-16">
        <div className="fade-up flex items-center gap-3">
          <Image src="/art/app-AppIcon.png" alt="" width={56} height={56} priority className="h-14 w-14 drop-shadow-xl" />
          <span className="display text-xl font-bold sm:text-2xl">CozyMacWeather</span>
        </div>
        <h1 className="display fade-up d1 mt-8 text-[13vw] font-extrabold leading-[0.95] sm:text-7xl md:text-8xl">
          Your desktop,<br /><span className="text-[var(--lamp)] drop-shadow-[0_4px_0_var(--ink)]">alive.</span>
        </h1>
        <p className="fade-up d2 mt-6 max-w-2xl text-lg text-[var(--muted)] sm:text-xl">
          Snow that piles up on your windows. Santa landing on your roof. Fireworks at midnight, a thunderstorm with Zeus —
          right on your Mac, around the apps you work in.
        </p>
        <div className="fade-up d3 mt-9 flex flex-col items-center gap-3">
          <a href="/download" className="btn">
            <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3v12m0 0l-5-5m5 5l5-5M4 19h16" /></svg>
            Download for Mac
          </a>
          <span className="text-sm text-[var(--muted)]">Free download · macOS 14 or later · Apple silicon &amp; Intel</span>
        </div>
        <Image src="/art/valentine-cupid.png" alt="" width={120} height={120} className="bob pointer-events-none absolute -left-4 top-40 hidden w-24 opacity-90 lg:block" />
        <Image src="/art/rain-zeus.png" alt="" width={140} height={140} className="bob pointer-events-none absolute -right-2 top-52 hidden w-28 opacity-90 [animation-delay:-2s] lg:block" />
      </section>

      {/* The themes */}
      <section className="fade-up d4 relative z-10 mt-14 px-5 sm:mt-20">
        <Gallery />
        <div className="stand" />
      </section>

      {/* What it does */}
      <section className="relative z-10 mx-auto mt-28 max-w-6xl px-5">
        <h2 className="display text-center text-4xl font-extrabold sm:text-5xl">Not a wallpaper. A little world.</h2>
        <div className="mt-12 grid gap-7 sm:grid-cols-2">
          {features.map((f, k) => (
            <div key={f.title} className={`card flex gap-5 p-6 ${k % 2 ? "sm:translate-y-8 sm:rotate-[0.6deg]" : "sm:-rotate-[0.6deg]"}`}>
              <Image src={`/art/${f.art}.png`} alt="" width={110} height={110} className="h-24 w-24 shrink-0 object-contain" />
              <div>
                <h3 className="display text-2xl font-bold">{f.title}</h3>
                <p className="mt-2 text-[15px] leading-relaxed text-[#3b3a52]">{f.text}</p>
              </div>
            </div>
          ))}
        </div>
      </section>

      {/* Install */}
      <section id="install" className="relative z-10 mx-auto mt-32 max-w-3xl px-5">
        <h2 className="display text-center text-4xl font-extrabold">Getting started</h2>
        <ol className="card mt-10 space-y-5 p-7 text-[15px] leading-relaxed">
          <li><b>1.</b> Download and double-click <b>CozyMacWeather.zip</b>, then drag <b>CozyMacWeather</b> into your <b>Applications</b> folder.</li>
          <li><b>2.</b> Open it. The first time, macOS says it can&apos;t check the app — click <b>Done</b>. Then open
            <b>System Settings → Privacy &amp; Security</b>, scroll down and click <b>Open Anyway</b> next to CozyMacWeather. macOS asks
            this only once, for apps downloaded from the web.</li>
          <li><b>3.</b> Pick a theme in the Dashboard — and watch your desktop come to life.</li>
        </ol>
        <div className="mt-8 flex flex-wrap items-center justify-center gap-4">
          <a href="/download" className="btn btn-ghost">Download for Mac</a>
          <a href="/CozyMacWeather-Manual.pdf" download className="btn btn-ghost">User Manual (PDF)</a>
        </div>
        <p className="mt-4 text-center text-sm text-[var(--muted)]">
          The manual has everything: every theme, Theme Studio, the easter eggs, Cozy TV, your subscription and troubleshooting.
        </p>
      </section>

      {/* Pricing */}
      <section id="pricing" className="relative z-10 mx-auto mt-32 max-w-6xl px-5">
        <h2 className="display text-center text-4xl font-extrabold">Pricing</h2>
        <div className="mt-10 grid gap-7 md:grid-cols-3">
          <div className="card p-7">
            <h3 className="display text-2xl font-bold">Free</h3>
            <p className="mt-1 text-3xl font-extrabold">$0</p>
            <ul className="mt-5 space-y-2 text-[15px] text-[#3b3a52]">
              <li>✓ The Rain theme with its whole world</li>
              <li>✓ Thunderstorms, Zeus &amp; Poseidon</li>
              <li>✓ Theme Studio</li>
            </ul>
            <a href="/download" className="btn btn-ghost mt-7">Download</a>
          </div>
          <div className="card relative p-7" style={{ background: "#fff6dc" }}>
            <h3 className="display text-2xl font-bold">Unlimited</h3>
            <p className="mt-1 text-3xl font-extrabold">$5 <span className="text-base font-semibold text-[#5a5870]">first month, then $10/month</span></p>
            <ul className="mt-5 space-y-2 text-[15px] text-[#3b3a52]">
              <li>✓ All nine themes, and every new one</li>
              <li>✓ Santa, fireworks, the egg hunt, Cupid…</li>
              <li>✓ Painted theme wallpapers</li>
              <li>✓ Cancel anytime</li>
            </ul>
            <a href="/buy" className="btn mt-7">Get Unlimited</a>
          </div>
          <div className="card relative p-7" style={{ background: "#ffe9ef" }}>
            <span className="absolute -top-3 right-6 rounded-full bg-[var(--ink)] px-3 py-1 text-xs font-bold tracking-wide text-white">UP TO 5 MACS</span>
            <h3 className="display text-2xl font-bold">Family Pack</h3>
            <p className="mt-1 text-3xl font-extrabold">$10 <span className="text-base font-semibold text-[#5a5870]">first month, then $20/month</span></p>
            <ul className="mt-5 space-y-2 text-[15px] text-[#3b3a52]">
              <li>✓ Everything in Unlimited</li>
              <li>✓ One key for up to 5 Macs</li>
              <li>✓ Share it with family and friends</li>
              <li>✓ Cancel anytime</li>
            </ul>
            <a href="/buy?plan=family" className="btn mt-7">Get the Family Pack</a>
          </div>
        </div>
      </section>

      {/* FAQ */}
      <section className="relative z-10 mx-auto mt-32 max-w-3xl px-5">
        <h2 className="display text-center text-4xl font-extrabold">Questions</h2>
        <div className="mt-10 space-y-4">
          {faq.map((f) => (
            <details key={f.q} className="card group p-5">
              <summary className="cursor-pointer list-none text-lg font-bold">{f.q}<span className="float-right transition group-open:rotate-45">+</span></summary>
              <p className="mt-3 text-[15px] leading-relaxed text-[#3b3a52]">{f.a}</p>
            </details>
          ))}
        </div>
      </section>

      <footer className="relative z-10 mt-32 border-t border-white/10 px-5 py-10 text-center text-sm text-[var(--muted)]">
        <div className="flex flex-wrap justify-center gap-6">
          <a href="/CozyMacWeather-Manual.pdf" download>User Manual</a><a href="/terms">Terms</a><a href="/privacy">Privacy</a><a href="mailto:info@cozymacweather.com">Contact</a>
        </div>
        <p className="mt-4">© {new Date().getFullYear()} CozyMacWeather. Payments are handled by Polar, our reseller and Merchant of Record.</p>
      </footer>
    </main>
  );
}
