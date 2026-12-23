import 'dart:convert';

import 'package:flutter_sing_box/flutter_sing_box.dart';

/// Parses standard subscription response headers without making assumptions
/// about provider-specific endpoints.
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

  static String profileName(Uri link, Map<String, dynamic> headers) {
    final title = headerValue(headers, 'profile-title');
    if (title != null && title.startsWith('base64:')) {
      try {
        final decoded = utf8.decode(base64.decode(title.substring(7)));
        if (decoded.trim().isNotEmpty) return decoded.trim();
      } catch (_) {
        // Fall through to Content-Disposition and finally the host name.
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
        } catch (_) {
          // Fall through to the host name.
        }
      }
      final plainName = RegExp(r'filename="?([^";]+)"?', caseSensitive: false)
          .firstMatch(disposition)
          ?.group(1);
      if (plainName != null && plainName.trim().isNotEmpty) return plainName.trim();
    }
    return link.host.isEmpty ? 'اشتراک LightX' : link.host;
  }
}
