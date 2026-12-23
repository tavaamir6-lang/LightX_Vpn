import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_sing_box/flutter_sing_box.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'subscription_metadata.dart';

class SubscriptionSnapshot {
  const SubscriptionSnapshot({
    required this.url,
    required this.name,
    required this.nodeCount,
    required this.updatedAt,
    required this.userInfo,
    required this.skippedOutbounds,
    this.accountStatus,
  });

  final String url;
  final String name;
  final int nodeCount;
  final DateTime updatedAt;
  final UserInfo? userInfo;
  final List<SkippedOutbound> skippedOutbounds;
  final String? accountStatus;

  factory SubscriptionSnapshot.fromJson(Map<String, dynamic> json) {
    final rawInfo = json['userInfo'];
    final rawSkipped = json['skippedOutbounds'];
    return SubscriptionSnapshot(
      url: json['url'] as String? ?? '',
      name: json['name'] as String? ?? 'اشتراک LightX',
      nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 0,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
      userInfo: rawInfo is Map<String, dynamic> ? UserInfo.fromJson(rawInfo) : null,
      skippedOutbounds: rawSkipped is List
          ? rawSkipped.whereType<Map>().map((item) => SkippedOutbound(
                tag: item['tag']?.toString() ?? '',
                type: item['type']?.toString() ?? '',
                reason: item['reason']?.toString() ?? '',
              )).toList(growable: false)
          : const [],
      accountStatus: json['accountStatus'] as String?,
    );
  }

  int get usedBytes => (userInfo?.upload ?? 0) + (userInfo?.download ?? 0);
  bool get isUnlimited => userInfo?.total == 0;

  int? get remainingBytes {
    final total = userInfo?.total;
    if (total == null || total == 0) return null;
    return (total - usedBytes).clamp(0, total).toInt();
  }

  DateTime? get expiresAt {
    final seconds = userInfo?.expire;
    if (seconds == null || seconds <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }
}

class SubscriptionDownloadException implements Exception {
  const SubscriptionDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

class SubscriptionParseException implements Exception {
  const SubscriptionParseException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Fetches, parses, validates and atomically installs a subscription config.
class SubscriptionRepository {
  static const savedUrlKey = 'subscription_url';
  static const snapshotKey = 'subscription_snapshot';

  /// PasarGuard's documented SFA rule returns native sing-box JSON.
  /// Avoid a generic UA containing "v2ray", which may select Xray JSON instead.
  static const lightXUserAgent = 'SFA/1.0';

  Future<SubscriptionSnapshot> importSubscription(Uri link) async {
    if (!link.hasAuthority || (link.scheme != 'https' && link.scheme != 'http')) {
      throw const SubscriptionDownloadException('لینک باید با http یا https شروع شود.');
    }

    late final ApiResult<dynamic> response;
    try {
      response = await NetworkService().fetchSubscription(
        link,
        userAgent: lightXUserAgent,
      );
    } catch (error) {
      throw SubscriptionDownloadException('دریافت اشتراک ناموفق بود: $error');
    }

    final headers = <String, dynamic>{...response.headers};
    headers.addAll(SubscriptionMetadata.parseBodyMetadata(response.data));

    late final ({SingBox singBox, List<SkippedOutbound> skipped}) parsed;
    try {
      parsed = await SingBoxConfigProvider.provideWithSkipped(response.data);
    } catch (error) {
      throw SubscriptionParseException('فرمت اشتراک پشتیبانی نمی‌شود یا کانفیگ معتبر نیست: $error');
    }

    final nodeCount = parsed.singBox.outbounds.where((outbound) {
      return !const {'direct', 'block', 'dns', 'selector', 'urltest'}.contains(outbound.type);
    }).length;
    if (nodeCount == 0) {
      throw const SubscriptionParseException('در اشتراک هیچ سرور قابل استفاده‌ای پیدا نشد.');
    }

    var userInfo = SubscriptionMetadata.parseUserInfo(headers);
    String? accountStatus;

    // PasarGuard exposes a documented /info endpoint. Use it only for its
    // /sub/{token} URL shape and only when the standard usage header is absent
    // or incomplete; failure here must not invalidate an otherwise good config.
    final needsInfo = userInfo == null ||
        userInfo.total == null ||
        userInfo.expire == null;
    if (needsInfo && SubscriptionMetadata.isPasarGuardSubscription(link)) {
      try {
        final infoResponse = await NetworkService().fetchSubscription(
          SubscriptionMetadata.infoUri(link),
          userAgent: lightXUserAgent,
        );
        final info = SubscriptionMetadata.parsePasarGuardInfo(infoResponse.data);
        accountStatus = info?.status;
        final fallback = info?.userInfo;
        if (fallback != null) {
          userInfo = UserInfo(
            upload: userInfo?.upload ?? fallback.upload,
            download: userInfo?.download ?? fallback.download,
            total: userInfo?.total ?? fallback.total,
            expire: userInfo?.expire ?? fallback.expire,
          );
        }
      } catch (error) {
        // The /info route is optional across panel versions and custom domains.
        // Keep the valid subscription and any standard headers already parsed.
        debugPrint('Optional PasarGuard info lookup failed: $error');
      }
    }

    final name = SubscriptionMetadata.profileName(link, headers);
    final directory = await CoreStorage.instance.getStorageDirectory();
    final configFile = File(p.join(directory.path, 'using_config.json'));
    final temporaryFile = File(p.join(directory.path, 'using_config.json.tmp'));

    try {
      await temporaryFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(parsed.singBox.toJson()),
        flush: true,
      );
      await temporaryFile.rename(configFile.path);
      CoreStorage.instance.setUsingConfig(directory.path);
      CoreStorage.instance.setSelectedProfileName(name);
    } catch (error) {
      try {
        if (await temporaryFile.exists()) await temporaryFile.delete();
      } catch (_) {}
      throw SubscriptionParseException('ذخیره امن تنظیمات اشتراک انجام نشد: $error');
    }

    final snapshot = SubscriptionSnapshot(
      url: link.toString(),
      name: name,
      nodeCount: nodeCount,
      updatedAt: DateTime.now(),
      userInfo: userInfo,
      skippedOutbounds: List.unmodifiable(parsed.skipped),
      accountStatus: accountStatus,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(savedUrlKey, link.toString());
    await prefs.setString(snapshotKey, jsonEncode({
      'url': snapshot.url,
      'name': snapshot.name,
      'nodeCount': snapshot.nodeCount,
      'updatedAt': snapshot.updatedAt.toIso8601String(),
      'userInfo': snapshot.userInfo?.toJson(),
      'accountStatus': snapshot.accountStatus,
      'skippedOutbounds': snapshot.skippedOutbounds
          .map((item) => {'tag': item.tag, 'type': item.type, 'reason': item.reason})
          .toList(),
    }));
    return snapshot;
  }
}
