# AmniShield Desktop Roadmap

**Last Updated:** December 2, 2026  
**Current Version:** `0.1.0+2026`

---

## Completed Baseline

- Cross-platform Flutter UI for **Linux**, **Windows**, and **macOS**
- Process monitoring & blocking (`ProcessBlockerService`: `taskkill` on Windows, `pkill`/`killall` on Linux/macOS)
- Website & category pack filtering (`adult_domains.txt`, `social_media_domains.txt`)
- Local Companion HTTP API (`127.0.0.1:48192`) with strict `Origin` allowlist for Browser Extension sync
- Interactive ScreenTime donut analytics (`InteractiveScreenTimeDonut`) & daily app limits
- Salted SHA-256 passcode protection
- Offline NIST P-256 ECDSA license verification & Stripe Checkout supporter flow
- Optional Supabase 6-digit PIN pairing & live policy sync (`CloudSyncService`)

---

## Upcoming Milestones

### Phase 2: Parity & Hardening
- Add Gambling domain blocklist pack (`gambling_domains`) aligned with AmniShield Android `v0.4.0`
- Add security-question passcode recovery (aligned with AmniShield Extension)
- Add Linux/macOS Chromium & Edge managed policy enforcement to `ExtensionEnforcerService`

### Phase 3: Advanced Focus & Schedules
- Port time-of-day and day-of-week schedules (`UniversalScheduleRule`)
- Add keyword/regex web filtering and configurable mindful challenge overlays
- Package native Linux AppImage / `.deb` and macOS `.dmg` release artifacts
