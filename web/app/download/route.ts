import { redirect } from "next/navigation";
import { after, type NextRequest } from "next/server";
import { K, count, dayOf } from "../lib/stats";

// The app's zip (CozyMacWeather/scripts/build-app.sh -> build/CozyMacWeather.zip), attached to the newest GitHub release
// as CozyMacWeather.zip — this link always points at the latest one. DOWNLOAD_URL (Vercel env) overrides it.
const LATEST = "https://github.com/justd1on/cozymacweather/releases/latest/download/CozyMacWeather.zip";
// Counted for the dashboard: ?from=update is the app's own update popup (web/public/updates.json), kept apart so the
// download count means new people.
export function GET(request: NextRequest) {
  const headers = request.headers, update = request.nextUrl.searchParams.get("from") === "update", d = dayOf();
  after(() => (update ? count(headers, [K.updates(d)]) : count(headers, [K.downloads(d)], [K.downloaders(d)])));
  redirect(process.env.DOWNLOAD_URL || LATEST);
}
