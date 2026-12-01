import { redirect } from "next/navigation";

// The app's zip (CozyMacWeather/scripts/build-app.sh -> build/CozyMacWeather.zip), hosted e.g. as a GitHub release.
export function GET() {
  redirect(process.env.DOWNLOAD_URL || "/#install");
}
