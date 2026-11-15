# Licensing & Pro activation

Snow (with accumulation, plowing and window shake) and the Christmas frame are free. Pro ($10 one-time) unlocks the
other 7 weather modes and the desktop toys.

## How a purchase unlocks Pro

1. The popover's **Unlock All Effects — $10** button opens `https://cozymacweather.com/buy`
   (`LicenseManager.checkoutURL`), which should redirect to Stripe Checkout.
2. After payment, the Stripe success page (or webhook) signs the order id and shows the buyer:
   - a button linking to `cozymacweather://activate?key=<license>`, which unlocks Pro instantly, and
   - the license key itself, for manual entry in the popover ("Already purchased? Enter your license key").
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

- `#if DEBUG` builds show a **Pro (debug)** switch in the popover footer (overrides the real license, persisted).
- The URL scheme only works from the packaged app: `scripts/build-app.sh`, then `open build/CozyMacWeather.app`.
- Reset: `defaults delete com.cozymacweather.app licenseKey`.
