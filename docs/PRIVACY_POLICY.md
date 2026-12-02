# AmniShield Desktop Privacy Policy

**Effective Date:** December 2, 2026  
**Last Updated:** December 2, 2026

---

## Our Commitment to Privacy

**Al-Haq Studio** builds AmniShield Desktop with privacy-first, local-first principles. Core application blocking, website filtering, usage tracking, and offline license verification run **100% locally on your device**.

---

## Data Stored Locally

All core configuration and usage data is stored locally on your machine using `SharedPreferences` (and `C:\ProgramData\AmnShield\config.json` on Windows for the local Guardian service):
- **Blocking Rules**: Blocked apps, custom whitelist exceptions, blocked domains, and pack toggles (Adult / Social Media).
- **Usage & Limits**: Local app and web usage counters and daily time limits.
- **Passcode Hash**: Stored using salted SHA-256 hashing (`ConfigSyncer`), never in plaintext once saved or migrated.
- **Offline License Key**: Verified locally using NIST P-256 ECDSA public-key cryptography without network calls.

---

## Local Companion Sync (`127.0.0.1:48192`)

When running on your computer, AmniShield Desktop exposes a local-only HTTP server on `http://127.0.0.1:48192` (`GuardianHttpService` / `GuardianService.cs`) so the AmniShield Browser Extension can synchronize your blocklists locally.
- Traffic never leaves `127.0.0.1`.
- Requests are restricted by an explicit `Origin` allowlist (`chrome-extension://`, `moz-extension://`, `localhost`, `127.0.0.1`, `https://app.amnishield.com`).

---

## Optional Cloud Sync & Supporter Checkout

- **Web Admin Console Pairing (Optional)**: If you explicitly link your device to `app.amnishield.com` using a 6-digit pairing PIN, AmniShield Desktop communicates with our Supabase backend (`jrgpmcomvibgklmvnxud.supabase.co`) to fetch your `policy_payload` and send device online heartbeats (`device_name`, `platform`, `last_heartbeat`). You can remain completely offline by not pairing.
- **Supporter Checkout (Optional)**: Choosing to support development opens Stripe Checkout via our Supabase Edge Function; payment details are handled directly by Stripe and are never seen or stored by AmniShield Desktop.

---

## What We Do Not Collect

- No background telemetry, crash uploads, or advertising SDKs.
- No on-device screenshots or remote inspection of your files or browsing content.

---

## Contact

For privacy or support inquiries: `support@alhaq.uk` | [amnishield.com](https://amnishield.com)
