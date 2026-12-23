import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lightx_vpn/features/subscription/subscription_metadata.dart';

void main() {
  group('SubscriptionMetadata.parseUserInfo', () {
    test('parses upload, download, total and expiry from PasarGuard-style header', () {
      final info = SubscriptionMetadata.parseUserInfo({
        'subscription-userinfo': [
          'upload=100; download=900; total=2000; expire=1900000000',
        ],
      });

      expect(info?.upload, 100);
      expect(info?.download, 900);
      expect(info?.total, 2000);
      expect(info?.expire, 1900000000);
    });

    test('handles header casing, whitespace and missing fields', () {
      final info = SubscriptionMetadata.parseUserInfo({
        'Subscription-Userinfo': ' upload=42 ; DOWNLOAD=58 ; total=100 ',
      });

      expect(info?.upload, 42);
      expect(info?.download, 58);
      expect(info?.total, 100);
      expect(info?.expire, isNull);
    });

    test('returns null for absent or invalid usage metadata', () {
      expect(SubscriptionMetadata.parseUserInfo({}), isNull);
      expect(SubscriptionMetadata.parseUserInfo({
        'subscription-userinfo': 'upload=x; total=unknown',
      }), isNull);
    });
  });

  group('SubscriptionMetadata.profileName', () {
    test('decodes base64 profile-title', () {
      final title = base64.encode(utf8.encode('LightX Premium'));
      expect(
        SubscriptionMetadata.profileName(
          Uri.parse('https://example.com/sub'),
          {'profile-title': 'base64:$title'},
        ),
        'LightX Premium',
      );
    });

    test('decodes RFC 5987 filename from Content-Disposition', () {
      expect(
        SubscriptionMetadata.profileName(
          Uri.parse('https://example.com/sub'),
          {'content-disposition': ["attachment; filename*=UTF-8''Light%20Speed"]},
        ),
        'Light Speed',
      );
    });

    test('falls back to the subscription host', () {
      expect(
        SubscriptionMetadata.profileName(
          Uri.parse('https://panel.example.org/sub'),
          {},
        ),
        'panel.example.org',
      );
    });
  });
}
