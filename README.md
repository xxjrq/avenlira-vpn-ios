# Avenlira VPN iOS corresponding source

Corresponding source for Avenlira VPN on iOS, version 1.0.0 (build 2), published by MY DUC STATIONERY TRADING COMPANY LIMITED. The iOS client source is provided under GPL-3.0-or-later. See component files for their respective licenses.

[Avenlira VPN for iOS Privacy Policy](https://xxjrq.github.io/avenlira-vpn-ios/privacy.html)

## Build

1. Install Flutter 3.44.5, Dart 3.12.2, Xcode 26.2 or later, and CocoaPods.
2. Run `flutter pub get` in this directory.
3. Run `flutter build ipa --release --no-codesign --build-number 2 --dart-define=APP_CHANNEL=gp` from the repository root. This creates the app and PacketTunnel archive. Before signing for the App Store, run `tool/prepare-ios-store-app.sh` with the archived `Runner.app` path to keep the supported OpenSSL device slice. To install or distribute a build, use an Apple Developer team and enable Network Extensions, App Groups and the shared Keychain group for both targets.

The Flutter dependency versions are in `pubspec.lock`. CocoaPods and Swift Package Manager use their respective lockfiles under `ios/`.

## Third-party source

- The vendored OpenVPN targets derive from [TunnelKit v6.3.2](https://github.com/partout-io/tunnelkit/tree/v6.3.2), commit `f2c0fb079e2a318a4717d5fb8daa8f149174dadd`. The local package removes unused WireGuard targets and pins OpenSSL-Apple. See `ios/Vendor/TunnelKit` for the corresponding code, license, and additional App Store permission. LZO retains its separate license.
- [OpenSSL-Apple 3.2.108 source and build recipes](https://github.com/passepartoutvpn/openssl-apple/tree/3.2.108) provide the pinned OpenSSL framework. The other Swift dependency is SwiftyBeaver, pinned in `Package.resolved`.
- The Yandex Flutter plugin is listed at version 8.7.0 with its Apache 2.0 license under `packages/`. Its Android registration and Dart source are present to resolve the shared Flutter project. The iOS binary has no Yandex SDK or registration.
