// The owner's login for the dashboard (/dashboard, /dashboard/affiliates, /dashboard/spin): the browser's own
// name-and-password box (HTTP Basic), with PARTNERS_USER / PARTNERS_PASSWORD from Vercel. Without them set, it stays
// locked. Used by the middleware (edge) and by the dashboard's buttons (server actions), so no Node-only imports.

/** Same length and same characters, without stopping early (so timing gives nothing away). */
function same(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export function ownerSignedIn(authorization: string | null) {
  const user = process.env.PARTNERS_USER, password = process.env.PARTNERS_PASSWORD;
  if (!user || !password || !authorization?.startsWith("Basic ")) return false;
  let given = "";
  try { given = atob(authorization.slice(6)); } catch { return false; }
  const at = given.indexOf(":");
  return at > 0 && same(given.slice(0, at), user) && same(given.slice(at + 1), password);
}
