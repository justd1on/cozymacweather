# Licensing & Pro activation

The **Rain** theme is free. **CozyMacWeather Unlimited** ($1 for the first month, then $5/month) unlocks the
Christmas theme (snow, desktop toys, Christmas frame, Santa) and every theme released later. In code, `isPro` means
Unlimited. Every launch on the free tier shows the Unlimited offer (`UpgradeView`).

> The checkout URL is a placeholder and the payment provider is not wired up yet. Until the subscription backend
> exists (brief v2, phase 7), activation still uses the offline signed keys below; a subscription will need a
> periodic server check so that cancelling actually re-locks the app.

## How a purchase unlocks Pro

1. The **Unlock Unlimited** buttons open `https://cozymacweather.com/buy`
   (`LicenseManager.checkoutURL`), which should redirect to the checkout.
2. After payment, the Stripe success page (or webhook) signs the order id and shows the buyer:
   - a button linking to `cozymacweather://activate?key=<license>`, which unlocks Pro instantly, and
   - the license key itself, for manual entry in Theme Studio → Settings → License.
3. The app verifies the signature **offline** with the embedded public key, so it never needs a network call.

## Key format

```
CMW1-<base64url(order id)>.<base64url(Ed25519 signature of the order id bytes)>
```

base64url = standard base64 with `+/` → `-_` and no `=` padding. Any stable order id works; the Stripe Checkout
Session id (`cs_…`) is the natural choice.

## Signing keys

- **Private key (seed):** `~/.config/cozymacweather/license-private-key` (32 bytes, base64). It lives outside the
  project on purpose, because this folder is a web server document root. Put it in the backend's environment and
  never commit, deploy or serve it.
- **Public key:** `LicenseManager.publicKey`.
- Rotating the pair means re-running `keygen` (after removing the old file) and shipping an app update; old keys stop
  working.

```sh
swift scripts/license-tool.swift keygen            # one time only
swift scripts/license-tool.swift sign cs_test_123  # prints a key + activation link (for testing / support)
```

## Backend (PHP, libsodium — verified against the app's verifier)

```php
$seed    = base64_decode(getenv('CMW_LICENSE_SEED'));          // contents of the private key file
$secret  = sodium_crypto_sign_secretkey(sodium_crypto_sign_seed_keypair($seed));
$b64url  = fn(string $d): string => rtrim(strtr(base64_encode($d), '+/', '-_'), '=');
$orderId = $session->id;                                        // Stripe Checkout Session id
$license = 'CMW1-' . $b64url($orderId) . '.' . $b64url(sodium_crypto_sign_detached($orderId, $secret));
$link    = 'cozymacweather://activate?key=' . $license;
```

Only issue a key after Stripe confirms the payment (`checkout.session.completed` / session `payment_status === 'paid'`).

## Development

- `#if DEBUG` builds show an **Unlimited (debug)** switch in Theme Studio → Settings (overrides the real license, persisted).
- The URL scheme only works from the packaged app: `scripts/build-app.sh`, then `open build/CozyMacWeather.app`.
- Reset: `defaults delete com.cozymacweather.app licenseKey`.
