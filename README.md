# Emoncms App (Android & iOS)

Modern cross-platform Flutter app for [Emoncms](https://emoncms.org) and [OpenEnergyMonitor](https://openenergymonitor.org).

## Features
- **Modern Left Hamburger Navigation** (`NavigationDrawer`) with quick multi-account switching.
- **All Feeds Browser & Multi-Feed Grapher** — search and filter feeds by tag, view live values, and overlay multiple feeds on an interactive touch-tooltip time-series chart (`1H`, `3H`, `6H`, `D`, `W`, `M`).
- **My Electric** — live power (W or cost/hr), today's energy (kWh or cost), power history graph, and daily kWh bar chart.
- **My Electric Flow** — live custom energy flow diagram (Solar PV, Grid Import/Export, Battery Charge/Discharge + SoC, Home Use), self-sufficiency & self-consumption metrics, and multi-series power flow graph.
- **My Heatpump** — live COP & 10-day SCOP, electric input vs. heat output power graph, flow/return/room/outside temperature graph, and daily heat vs. electricity bar chart.
- **QR Code Account Setup & Local LAN Support** — scan the QR code from your Emoncms My Account page (works on Android CameraX & iOS AVFoundation) and connect to both `emoncms.org` (HTTPS) and local emonPi / emonBase servers (HTTP).
- **Google Play Store Continuity** — uses `applicationId = org.emoncms.myapps` (`version 3.0.0+200`) and automatically migrates saved accounts from legacy Android 2.x installations on first launch.

## Development

```bash
flutter pub get
flutter test
flutter run
```

## Building Releases

```bash
# Android test APK
flutter build apk --debug

# Android Play Store bundle (.aab)
flutter build appbundle --release

# iOS (on macOS with Xcode)
flutter build ipa --release
```
