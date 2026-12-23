# LightX VPN — Native Android rebuild

This branch starts the Native Android rebuild of LightX VPN.

## Architecture

- Native Android application (Kotlin + Jetpack Compose) based on the maintained upstream Android client [2dust/v2rayNG](https://github.com/2dust/v2rayNG).
- Xray Android library is retrieved from the release matching the pinned AndroidLibXrayLite submodule.
- The upstream hev-socks5-tunnel submodule supplies the TUN helper.
- LightX branding is applied by `scripts/brand-upstream.sh`. The upstream Kotlin namespace is kept intact for compatibility while the installed application ID becomes `com.lightspeed.lightx`.

## Build

Push to `native-rebuild` or run **Build LightX Native Android** manually from GitHub Actions. The workflow checks out a pinned upstream commit, initializes its submodules, applies the LightX package/app-label changes, builds the native helpers and Xray AAR, and produces an APK artifact.

## Planned LightX work

1. Replace the upstream home screen with the LightX black / blue / gold design.
2. Keep the upstream VPN service and protocol parsers; do not reimplement transport/security primitives.
3. Add a subscription dashboard for upload, download, quota, remaining traffic, expiry and account status.
4. Harden subscription import/update for PasarGuard and common V2Ray subscription encodings.
5. Add manual/automatic server selection, batch latency tests and safe background refresh.
6. Add regression tests and device-level VPN connection checks before calling a release stable.

## Upstream and licensing

The Android client is derived from [2dust/v2rayNG](https://github.com/2dust/v2rayNG), licensed under GPL-3.0. Its Xray and TUN components are separate upstream projects with their own notices and terms. Preserve all upstream copyright/license notices and publish the complete corresponding source, including LightX modifications, whenever distributing binaries as required by the applicable licenses.

Pinned v2rayNG source commit: `8633817184b866300884336bdbcd065d1135ccd4`.
