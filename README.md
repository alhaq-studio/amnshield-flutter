# AmniShield Desktop - Unified Guardian

A cross-platform Flutter desktop application for **Linux**, **Windows**, and **macOS** that unifies application blocking, website domain filtering, screen-time usage tracking, browser extension sync, and optional Supabase cloud pairing.

## Architecture Overview

```text
lib/
├── main.dart                         # App entry, deep links (amnishield://), HTTP & CloudSync init
├── screens/
│   ├── main_gate_screen.dart         # Onboarding & salted SHA-256 passcode gate
│   ├── onboarding_screen.dart        # 4-step setup wizard & offline ECDSA key check
│   ├── control_panel_screen.dart     # Main tabbed desktop shell
│   └── tabs/
│       ├── dashboard_tab.dart        # Shield toggle, metrics & focus session presets
│       ├── app_blocker_tab.dart      # App blocklist & process whitelist
│       ├── web_filter_tab.dart       # Custom domains, Adult & Social packs, Extension status
│       ├── usage_tab.dart            # ScreenTime donut, app & web usage, daily limits
│       └── security_tab.dart         # Passcode, process exceptions, themes
├── services/
│   ├── app_discovery_service.dart    # Cross-platform installed & running app discovery
│   ├── app_icon_service.dart         # Windows executable icon extraction
│   ├── app_usage_service.dart        # Real-time app/web usage tracking & daily limit enforcement
│   ├── cloud_sync_service.dart       # Supabase 6-digit PIN pairing & policy sync
│   ├── config_syncer.dart            # SharedPreferences + salted SHA-256 + config.json sync
│   ├── extension_enforcer_service.dart # Windows Chrome/Edge managed policy enforcement
│   ├── guardian_http_service.dart    # Local HTTP API on 127.0.0.1:48192 (Origin allowlisted)
│   ├── license_service.dart          # Offline NIST P-256 ECDSA license verification
│   ├── payment_manager.dart          # Stripe Checkout via Supabase Edge Function
│   └── process_blocker_service.dart  # Process monitor (taskkill / pkill / killall)
└── widgets/                          # Dialogs, custom donut chart, window controls
guardian-service/                     # Optional Windows background service (GuardianService.cs)
```

## Setup & Build

### Prerequisites
- Flutter SDK `3.47+` / Dart `3.13+`
- **Linux**: `clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`
- **Windows**: Visual Studio C++ Build Tools (and Inno Setup 6 for installer packaging)

### Commands
```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build linux --release
```

## Key Features
- **Application Blocker**: Monitors running processes every 2.5s and terminates blocked apps while protecting system processes and user-configured exceptions.
- **Website & Category Filtering**: Evaluates custom domains, the built-in Adult blocklist (`assets/blocklists/adult_domains.txt`), and the Social Media pack (`assets/blocklists/social_media_domains.txt`), syncing live with the AmniShield Browser Extension over `http://127.0.0.1:48192`.
- **Usage Tracker & Daily Limits**: Tracks active application and web usage with an interactive `InteractiveScreenTimeDonut` chart and enforces daily app limits.
- **Passcode Security**: Salted SHA-256 passcode storage with automatic legacy plaintext migration.
- **Offline-First Pro Licensing**: NIST P-256 ECDSA (`SHA256withECDSA`) verification works 100% offline.
- **Optional Cloud Pairing**: 6-digit PIN pairing and `amnishield://pair` deep links with `app.amnishield.com` via Supabase.

## License & Related Projects
- **AmniShield Android**: Kotlin / Jetpack Compose Android app
- **AmniShield Extension**: WXT / React Manifest V3 browser extension
- **Website & Console**: [amnishield.com](https://amnishield.com) | [app.amnishield.com](https://app.amnishield.com)
