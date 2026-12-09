import type { NextRequest } from "next/server";
import { K, count, dayOf, isTestRound } from "../../lib/stats";

// The page-view beacon (app/Track.tsx). Real browsers only (it runs from the page's script); counted anonymously,
// see lib/stats.ts. Always answers 204, whatever happens.
export async function POST(request: NextRequest) {
  try {
    const { path } = (await request.json()) as { path?: unknown };
    if (typeof path === "string" && path.startsWith("/") && path.length < 200 && !/^\/(dashboard|partners|p\/|api\/)/.test(path)) {
      const d = dayOf();
      const once = [K.visitors(d)];
      if (path === "/spin") {
        const round = request.cookies.get("cmw_unlocked")?.value;
        if (!isTestRound(round)) once.push(round ? K.spinOpen(d) : K.spinLocked(d));
      }
      await count(request.headers, [K.views(d)], once);
    }
  } catch {}
  return new Response(null, { status: 204 });
}
