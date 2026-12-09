// Partner names (refs), shared by the middleware and the partner pages. A partner's link is cozymacweather.com/<ref>,
// so a ref can't be the name of one of the site's own pages.
export const REF = /^[a-z0-9_-]{1,32}$/;
export const RESERVED = new Set([
  "buy", "download", "thanks", "terms", "privacy", "partners", "p", "go", "art", "shots", "api", "admin", "app", "install",
  "pricing", "faq", "spin", "unlock-cmw8492x", "dashboard", "support", "help", "login", "account", "robots", "sitemap", "icon", "apple-icon", "favicon", "_next",
]);
export const isRef = (s: string) => REF.test(s) && !RESERVED.has(s);
