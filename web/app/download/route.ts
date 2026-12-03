import { redirect } from "next/navigation";

// The app's zip (CozyMacWeather/scripts/build-app.sh -> build/CozyMacWeather.zip), attached to the newest GitHub release
// as CozyMacWeather.zip — this link always points at the latest one. DOWNLOAD_URL (Vercel env) overrides it.
const LATEST = "https://github.com/justd1on/cozymacweather/releases/latest/download/CozyMacWeather.zip";
export function GET() {
  redirect(process.env.DOWNLOAD_URL || LATEST);
}
