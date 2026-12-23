import 'dart:convert';

import 'package:flutter_sing_box/flutter_sing_box.dart';

class PasarGuardInfo {
  const PasarGuardInfo({required this.userInfo, this.status});

  final UserInfo? userInfo;
  final String? status;
}

/// Parses standard subscription response headers and PasarGuard metadata.
class SubscriptionMetadata {
  const SubscriptionMetadata._();

  static String? headerValue(Map<String, dynamic> headers, String name) {
    final wanted = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() != wanted) continue;
      final value = entry.value;
      if (value is List && value.isNotEmpty) return value.first.toString();
      if (value != null) return value.toString();
    }
    return null;
  }

  /// Some PasarGuard deployments place metadata in comment lines in the body
  /// instead of HTTP headers. Base64 link lists may wrap those comments too.
  static Map<String, dynamic> parseBodyMetadata(dynamic body) {
    if (body is! String || body.trim().isEmpty) return const {};
    final candidates = <String>[body.trim()];
    final compact = body.trim().replaceAll(RegExp(r'\s+'), '');
    try {
      final decoded = utf8.decode(base64.decode(base64.normalize(compact)));
      if (decoded.isNotEmpty) candidates.add(decoded);
    } catch (_) {
      try {
        final decoded = utf8.decode(base64Url.decode(base64.normalize(compact)));
        if (decoded.isNotEmpty) candidates.add(decoded);
      } catch (_) {}
    }

    const supported = {
      'subscription-userinfo',
      'profile-title',
      'profile-update-interval',
      'profile-web-page-url',
      'support-url',
      'announce',
      'announce-url',
    };
    final result = <String, dynamic>{};
    for (final candidate in candidates) {
      for (final line in const LineSplitter().convert(candidate)) {
        final match = RegExp(r'^\s*#\s*([a-z0-9-]+)\s*:\s*(.*?)\s*$', caseSensitive: false)
            .firstMatch(line);
        if (match == null) continue;
        final key = match.group(1)!.toLowerCase();
        if (supported.contains(key)) result[key] = match.group(2) ?? '';
      }
    }
    return result;
  }

  static UserInfo? parseUserInfo(Map<String, dynamic> headers) {
    final raw = headerValue(headers, 'subscription-userinfo');
    if (raw == null || raw.trim().isEmpty) return null;

    final values = <String, int>{};
    for (final part in raw.split(';')) {
      final pair = part.trim().split('=');
      if (pair.length != 2) continue;
      final key = pair.first.trim().toLowerCase();
      final value = int.tryParse(pair.last.trim());
      if (value != null && const {'upload', 'download', 'total', 'expire'}.contains(key)) {
        values[key] = value;
      }
    }
    if (values.isEmpty) return null;
    return UserInfo(
      upload: values['upload'],
      download: values['download'],
      total: values['total'],
      expire: values['expire'],
    );
  }

  static PasarGuardInfo? parsePasarGuardInfo(dynamic body) {
    if (body is! Map) return null;
    final used = (body['used_traffic'] as num?)?.toInt();
    final total = (body['data_limit'] as num?)?.toInt();
    final rawExpire = body['expire'];
    int? expire;
    if (rawExpire is num) {
      expire = rawExpire.toInt();
    } else if (rawExpire is String && rawExpire.isNotEmpty) {
      final parsedDate = DateTime.tryParse(rawExpire);
      if (parsedDate != null) expire = parsedDate.millisecondsSinceEpoch ~/ 1000;
    }

    final userInfo = (used != null || total != null || expire != null)
        ? UserInfo(upload: 0, download: used, total: total, expire: expire)
        : null;
    return PasarGuardInfo(
      userInfo: userInfo,
      status: body['status']?.toString(),
    );
  }

  static bool isPasarGuardSubscription(Uri link) {
    final segments = link.pathSegments;
    return segments.length >= 2 && segments.first.toLowerCase() == 'sub';
  }

  static Uri infoUri(Uri link) {
    final basePath = link.path.endsWith('/')
        ? link.path.substring(0, link.path.length - 1)
        : link.path;
    return link.replace(path: '$basePath/info', query: null, fragment: null);
  }

  static String profileName(Uri link, Map<String, dynamic> headers) {
    final title = headerValue(headers, 'profile-title');
    if (title != null && title.isNotEmpty) {
      if (title.startsWith('base64:')) {
        try {
          final decoded = utf8.decode(base64.decode(title.substring(7)));
          if (decoded.trim().isNotEmpty) return decoded.trim();
        } catch (_) {
          // Fall through to URL decoding.
        }
      }
      try {
        final decoded = Uri.decodeComponent(title);
        if (decoded.trim().isNotEmpty) return decoded.trim();
      } catch (_) {
        if (title.trim().isNotEmpty) return title.trim();
      }
    }

    final disposition = headerValue(headers, 'content-disposition');
    if (disposition != null) {
      final encodedName = RegExp(r"filename\*=UTF-8''([^;]+)", caseSensitive: false)
          .firstMatch(disposition)
          ?.group(1);
      if (encodedName != null) {
        try {
          final decoded = Uri.decodeComponent(encodedName);
          if (decoded.trim().isNotEmpty) return decoded.trim();
        } catch (_) {}
      }
      final plainName = RegExp(r'filename="?([^";]+)"?', caseSensitive: false)
          .firstMatch(disposition)
          ?.group(1);
      if (plainName != null && plainName.trim().isNotEmpty) return plainName.trim();
    }
    return link.host.isEmpty ? 'اشتراک LightX' : link.host;
  }
}
