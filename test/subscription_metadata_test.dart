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

  group('SubscriptionMetadata.parseBodyMetadata', () {
    test('reads PasarGuard metadata comment lines', () {
      final headers = SubscriptionMetadata.parseBodyMetadata(
        '#profile-title: LightX%20Premium\n'
        '#subscription-userinfo: upload=10; download=90; total=1000; expire=1900000000\n'
        '#profile-update-interval: 12\n'
        'vless://node.example:443',
      );

      expect(headers['profile-title'], 'LightX%20Premium');
      expect(headers['profile-update-interval'], '12');
      expect(
        SubscriptionMetadata.parseUserInfo(headers)?.download,
        90,
      );
    });

    test('reads metadata comments wrapped in Base64', () {
      final body = base64.encode(utf8.encode(
        '#subscription-userinfo: upload=1; download=2; total=3; expire=1900000000\n'
        'vless://node.example:443',
      ));
      final headers = SubscriptionMetadata.parseBodyMetadata(body);
      expect(SubscriptionMetadata.parseUserInfo(headers)?.total, 3);
    });
  });

  group('SubscriptionMetadata.profileName', () {
    test('decodes Base64 profile-title', () {
      final title = base64.encode(utf8.encode('LightX Premium'));
      expect(
        SubscriptionMetadata.profileName(
          Uri.parse('https://example.com/sub'),
          {'profile-title': 'base64:$title'},
        ),
        'LightX Premium',
      );
    });

    test('decodes URL-encoded profile-title', () {
      expect(
        SubscriptionMetadata.profileName(
          Uri.parse('https://example.com/sub'),
          {'profile-title': 'LightX%20Premium'},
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

  group('SubscriptionMetadata.parsePasarGuardInfo', () {
    test('maps PasarGuard traffic, quota, expiry and status', () {
      final info = SubscriptionMetadata.parsePasarGuardInfo({
        'used_traffic': 1200,
        'data_limit': 5000,
        'expire': '2030-01-01T00:00:00+00:00',
        'status': 'active',
      });

      expect(info?.status, 'active');
      expect(info?.userInfo?.upload, 0);
      expect(info?.userInfo?.download, 1200);
      expect(info?.userInfo?.total, 5000);
      expect(info?.userInfo?.expire, DateTime.utc(2030).millisecondsSinceEpoch ~/ 1000);
    });

    test('supports unlimited quota and no expiry', () {
      final info = SubscriptionMetadata.parsePasarGuardInfo({
        'used_traffic': 200,
        'data_limit': 0,
        'expire': null,
        'status': 'active',
      });

      expect(info?.userInfo?.total, 0);
      expect(info?.userInfo?.expire, isNull);
    });
  });

  test('builds the PasarGuard info endpoint from a subscription URL', () {
    expect(
      SubscriptionMetadata.infoUri(Uri.parse('https://panel.example/sub/token?format=sing_box')).toString(),
      'https://panel.example/sub/token/info',
    );
    expect(
      SubscriptionMetadata.isPasarGuardSubscription(Uri.parse('https://panel.example/sub/token')),
      isTrue,
    );
    expect(
      SubscriptionMetadata.isPasarGuardSubscription(Uri.parse('https://example.org/subscribe/token')),
      isFalse,
    );
  });
}
