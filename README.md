# LightX VPN

Android VPN client with a Persian-first interface and the sing-box engine.

## Subscription pipeline

- Downloads remote HTTP/HTTPS subscriptions.
- Parses supported sing-box JSON, Clash YAML and Base64-encoded share-link lists.
- Validates the parsed configuration and records skipped unsupported outbounds with reasons.
- Reads standard `subscription-userinfo`, `profile-title` and `content-disposition` response headers.
- Writes the active sing-box configuration atomically to the app's private storage.
- Keeps the subscription URL and usage metadata locally for refresh and display.

Xray JSON export conversion and provider-specific PasarGuard endpoints are not claimed as supported yet; they will be implemented and tested separately.

## Build and verification

GitHub Actions generates the Android project, resolves packages, runs static analysis and unit tests, then builds a release APK.

## Licensing

The current `flutter_sing_box` integration and sing-box core are GPL-3.0 family components. Before distributing LightX binaries, review and satisfy the corresponding source-code, license-notice and upstream naming requirements. This repository is public; do not treat the current build as a proprietary closed-source distribution.
