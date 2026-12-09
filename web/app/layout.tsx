import type { Metadata } from "next";
import { Gluten, Figtree } from "next/font/google";
import "./globals.css";
import { Analytics } from "@vercel/analytics/next";
import Track from "./Track";

const display = Gluten({ subsets: ["latin"], variable: "--font-display", weight: ["500", "700", "800"] });
const body = Figtree({ subsets: ["latin"], variable: "--font-body" });

export const metadata: Metadata = {
  metadataBase: new URL("https://cozymacweather.com"),
  title: "CozyMacWeather — your Mac desktop, alive",
  description: "Snow that piles up on your windows, Santa on your roof, fireworks at midnight, a thunderstorm with Zeus. A living desktop for your Mac.",
  openGraph: { title: "CozyMacWeather — your Mac desktop, alive", images: ["/shots/christmas-desk.jpg"] },
  icons: { icon: "/art/app-AppIcon.png", apple: "/art/app-AppIcon.png" },
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body className={`${display.variable} ${body.variable}`}>{children}<Analytics /><Track /></body>
    </html>
  );
}
