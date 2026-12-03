import "server-only";
import { list } from "@vercel/blob";
import { REF } from "./refs";

// Is <ref> a partner right now? A partner is "on the books" while the partners/ref/<ref> record exists; "remove"
// on the /partners page deletes it. A partner's token and affiliate name never expire on their own (the token is
// derived from PARTNERS_KEY), so this is what actually stops a removed partner's page and their earnings.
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
