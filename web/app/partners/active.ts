import { list, put } from "@vercel/blob";
import { REF } from "./refs";

// Is <ref> a partner right now? A partner is "on the books" while the partners/ref/<ref> record exists; "remove"
// on the /partners page deletes it. A partner's token and affiliate name never expire on their own (the token is
// derived from PARTNERS_KEY), so this is what actually stops a removed partner's page and their earnings.
// (No "server-only" here: the middleware, which runs on the edge, imports recordClick.)
export async function isActivePartner(ref: string): Promise<boolean> {
  if (!REF.test(ref)) return false;
  // Can't reach the store? Don't punish a real partner by dropping their credit — treat them as active.
  if (!process.env.BLOB_STORE_ID && !process.env.BLOB_READ_WRITE_TOKEN) return true;
  try {
    const { blobs } = await list({ prefix: `partners/ref/${ref}`, limit: 100 });
    return blobs.some((b) => b.pathname === `partners/ref/${ref}`);
  } catch {
    return true; // fail open: an outage must never cost a partner their attribution
  }
}

// One record per person who opens a partner's link (partners/click/<ref>/<epoch ms>). The caller only calls this for
// a browser that didn't already carry this partner's cookie, so the count is unique people (within the 60-day window),
// not raw hits. A missed count must never break the redirect, so every failure is swallowed.
export async function recordClick(ref: string): Promise<void> {
  if (!REF.test(ref)) return;
  if (!process.env.BLOB_STORE_ID && !process.env.BLOB_READ_WRITE_TOKEN) return;
  const pathname = `partners/click/${ref}/${Date.now()}`;
  try {
    try { await put(pathname, "1", { access: "private", addRandomSuffix: false, allowOverwrite: true }); }
    catch { await put(pathname, "1", { access: "public", addRandomSuffix: false, allowOverwrite: true }); }
  } catch { /* ignore */ }
}
