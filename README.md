# LightX VPN

Android VPN client with a Persian-first interface and the sing-box engine.

## Subscription pipeline

- Requests PasarGuard-compatible sing-box output with the documented `SFA/1.0` client identifier. This avoids a generic User-Agent containing `v2ray`, which can cause PasarGuard rules to return Xray JSON instead.
- Downloads remote HTTP/HTTPS subscriptions.
- Parses supported sing-box JSON, Clash YAML and Base64-encoded share-link lists through the sing-box integration.
- Supports the current parser's VLESS, VMess, Trojan, Shadowsocks, Hysteria, Hysteria2, TUIC and other sing-box outbound types, subject to the bundled core's capabilities.
- Reads standard `subscription-userinfo`, `profile-title`, `content-disposition`, `profile-update-interval` and support headers.
- Reads PasarGuard metadata comment lines when a panel places metadata in the subscription body.
- For PasarGuard-style `/sub/{token}` URLs, optionally reads `/info` when standard quota or expiry headers are incomplete.
- Validates the parsed configuration and records skipped unsupported outbounds with reasons.
- Writes the active sing-box configuration atomically to the app's private storage.
- Keeps the subscription URL, manual server selection and usage metadata locally for refresh and display.

## Current limitations

- Full Xray-core JSON conversion is not implemented yet. For PasarGuard, LightX requests sing-box output by default. A provider that only serves Xray JSON will receive a clear import error until the converter is added.
- Provider-specific endpoints are optional; if a PasarGuard `/info` request is unavailable, the app continues using the standard subscription headers.
- Automatic server selection depends on the subscription including a usable `urltest` group. Manual selection is available for selectable groups.

## Build and verification

GitHub Actions generates the Android project, sets the plugin-required Android minimum SDK, resolves packages, runs static analysis and unit tests, then builds a release APK.

## Licensing

The current `flutter_sing_box` integration and sing-box core are GPL-3.0 family components. Before distributing LightX binaries, review and satisfy the corresponding source-code, license-notice and upstream naming requirements. This repository is public; do not treat the current build as a proprietary closed-source distribution.
