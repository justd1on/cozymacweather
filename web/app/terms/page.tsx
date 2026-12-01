import type { Metadata } from "next";
export const metadata: Metadata = { title: "Terms — CozyMacWeather" };

export default function Terms() {
  return (
    <main className="mx-auto max-w-2xl px-5 py-16 leading-relaxed">
      <h1 className="display text-4xl font-extrabold">Terms</h1>
      <div className="card mt-8 space-y-4 p-7 text-[15px] text-[#3b3a52]">
        <p><b>The app.</b> CozyMacWeather is a desktop app for macOS. The download and the Rain theme are free. The other themes need a CozyMacWeather Unlimited subscription.</p>
        <p><b>Unlimited.</b> $5 for the first month, then $10 per month, renewing automatically until you cancel. You can cancel at any time from the link in your receipt email (the Polar customer portal); you keep Unlimited until the end of the period you have paid for. When the subscription ends, the app goes back to the free Rain theme.</p>
        <p><b>Payments.</b> Orders are processed by Polar Software Inc., our online reseller and Merchant of Record, which also handles taxes, invoices and refunds. Polar&apos;s own terms apply to the purchase.</p>
        <p><b>No refunds.</b> All payments are final and are not refunded, except where the law requires it. You can cancel your
          subscription at any time: you won&apos;t be charged again, and you keep Unlimited until the end of the period you have already paid for.
          Try the free Rain theme first to see how CozyMacWeather runs on your Mac.</p>
        <p><b>The software</b> is provided as is. Your license is for your own use on your own Macs; please don&apos;t share your key.</p>
        <p>Questions: <a className="underline" href="mailto:hello@cozymacweather.com">hello@cozymacweather.com</a></p>
      </div>
    </main>
  );
}
