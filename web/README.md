# cozymacweather.com

The website: Next.js (App Router, Tailwind) for Vercel. Download first, pricing further down; payments through
[Polar](https://polar.sh) (Merchant of Record: it handles VAT/sales tax and issues the license keys).

```sh
npm install
npm run dev        # http://localhost:3000
```

## Going live — checklist

1. **Polar** (free to sign up, no monthly fee on the Starter plan, a percentage per sale):
   - Create the organization and the product **CozyMacWeather Unlimited**: a monthly subscription at **$10/month**, with a
     **$5 off the first month** discount applied to the checkout link (or a first-month price, if Polar offers it).
   - Add a **License Keys** benefit to the product (no expiry; Polar revokes it when the subscription ends).
   - Create a **checkout link** for the product; set its **success URL** to
     `https://cozymacweather.com/thanks?checkout_id={CHECKOUT_ID}`.
   - Create an **organization access token** (scopes: `checkouts:read`, `license_keys:read`).
2. **The app**: put the Polar organization id into `CozyMacWeather/Support/Info.plist` → `PolarOrganizationID`, then
   `CozyMacWeather/scripts/build-app.sh` (universal build + `build/CozyMacWeather.zip`).
3. **The download**: upload `build/CozyMacWeather.zip` somewhere public (e.g. a GitHub release asset).
4. **Vercel**: import the repository, root directory `web/`, and set the environment variables from `.env.example`.
   Point the domain cozymacweather.com at the project.
5. Test the whole path once in Polar's **sandbox** (`POLAR_API_BASE=https://sandbox-api.polar.sh`, and the app's
   `PolarAPIBase` likewise), then switch both back.

## Pages

- `/` — the landing page; the theme shots in `public/shots` come from `CozyMacWeather/scripts/make_promo_shots.sh`.
- `/download` → `DOWNLOAD_URL`, `/buy` → `POLAR_CHECKOUT_URL` (the app's "Unlock Unlimited" opens `/buy`).
- `/thanks` — after checkout: looks up the order's license key and offers `cozymacweather://activate?key=…`.
- `/terms`, `/privacy`.

## Releasing an update

1. Raise the version in `CozyMacWeather/Support/Info.plist`: `CFBundleShortVersionString` (e.g. `1.1`) and
   `CFBundleVersion` (`2`, `3`, … one more each time).
2. `CozyMacWeather/scripts/build-app.sh` → upload `build/CozyMacWeather.zip` as the new download.
3. Edit `web/public/updates.json` — `version` to the new number, `notes` to a line or two about what's new — and push.
   Within a day every running copy shows "A new version of CozyMacWeather is available" (Download / Later / Skip).
   Settings → Updates → Check for Updates checks at once.
