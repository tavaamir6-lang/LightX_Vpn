# LightX VPN

Android VPN client built with Flutter and sing-box.

## Initial foundation

- Persian-first interface with a dark blue / black visual theme.
- Remote subscription import.
- Subscription URL saved locally.
- Silent refresh on app resume and every 15 minutes.
- VPN start/stop controls.
- Live upload and download counters from sing-box.

## Build

GitHub Actions generates the Android platform project, resolves Flutter packages, runs static analysis and tests, then builds a release APK.

## Compatibility

Subscription formats and protocols depend on the sing-box core and the selected subscription output. Unsupported or invalid content must be reported clearly.

## License notice

The current sing-box Flutter integration dependency is distributed under GPL-3.0. Review its license and the project's distribution obligations before publishing binaries.
