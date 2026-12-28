# Emoncms App (Android & iOS)

Modern cross-platform Flutter app for [Emoncms](https://emoncms.org) and [OpenEnergyMonitor](https://openenergymonitor.org).

## Features
- **Modern Left Hamburger Navigation** (`NavigationDrawer`) with quick multi-account switching.
- **Username & Password Login** — sign in directly with your Emoncms username & password (`/user/auth.json` retrieves your Read API key without storing your password), with **API Key** and **QR Code** login available as fallbacks.
- **All Feeds Browser & Multi-Feed Grapher** — search and filter feeds by tag, view live values, and overlay multiple feeds on an interactive touch-tooltip native chart (`1H`, `3H`, `6H`, `D`, `W`, `M`).
- **Saved Graphs (Native Grapher)** — browse saved graphs from `/graph/getall.json` and plot them directly in the native Flutter grapher with their saved feeds, colors, fill, scale, delta, and time range.
- **My Electric (Native)** — live power (W or cost/hr), today's energy (kWh or cost), power history graph, and daily kWh bar chart.
- **My Electric Flow & My Heatpump (WebView)** — embeds the full Emoncms web apps (`/app/view?name=MyElectricFlow&readkey=...` and `/app/view?name=MyHeatpump&readkey=...`), auto-discovering configured apps from `/app/list.json`.
- **Dashboards (WebView)** — browse all Emoncms dashboards (`/dashboard/list.json`) and view them in an embedded WebView (`/dashboard/view?id=...&readkey=...&embed=1`).
- **Google Play Store Continuity** — uses `applicationId = org.emoncms.myapps` (`version 3.1.0+201`) and automatically migrates saved accounts from legacy Android 2.x installations on first launch.

## Development

```bash
flutter pub get
flutter test
flutter run
```

## Building Releases

```bash
# Android test APK
flutter build apk --release

# Android Play Store bundle (.aab)
flutter build appbundle --release

# iOS (on macOS with Xcode)
flutter build ipa --release
```

## Android Release Signing (Play Store & In-Place Upgrades)

By default, release builds fall back to Android debug signing so local and PR test builds work out of the box. To sign builds consistently (enabling in-place APK upgrades without uninstalling, and producing Play Store-ready `.aab` bundles), configure your signing keystore in one of two ways:

### Option 1: GitHub Actions Secrets (Recommended for CI)
Add these four repository secrets under **Settings → Secrets and variables → Actions**:
- `ANDROID_KEYSTORE_BASE64` — base64-encoded `.jks` / `.keystore` file (`base64 -w0 your-release.keystore`)
- `ANDROID_KEYSTORE_PASSWORD` — keystore password
- `ANDROID_KEY_ALIAS` — key alias
- `ANDROID_KEY_PASSWORD` — key password

### Option 2: Local `android/key.properties` (git-ignored)
Create `android/key.properties`:
```properties
storeFile=/absolute/path/to/your-release.keystore
storePassword=your-keystore-password
keyAlias=your-key-alias
keyPassword=your-key-password
```
