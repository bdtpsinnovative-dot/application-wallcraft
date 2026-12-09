import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';

class AppMenuConfigService {
  static const String _prefsKey = 'app_menu_visibility_v1';

  static const Map<String, bool> defaultVisibility = {
    'lead_checkin': true,
    'price_check': true,
    'stock_management': true,
    'pi_records': true,
    'pool_project': true,
    'tracking': false,
    'ai_expert': true,
    'ai_search': false,
    'price_check_ai_search': true,
  };

  static final ValueNotifier<Map<String, bool>> visibility =
      ValueNotifier<Map<String, bool>>(Map<String, bool>.from(defaultVisibility));

  static bool _isFetching = false;

  static bool isVisible(String key) {
    return visibility.value[key] ?? defaultVisibility[key] ?? true;
  }

  static Map<String, bool> _normalize(dynamic raw) {
    final normalized = Map<String, bool>.from(defaultVisibility);
    if (raw is Map) {
      for (final key in defaultVisibility.keys) {
        final val = raw[key];
        if (val is bool) {
          normalized[key] = val;
        }
      }
    }
    return normalized;
  }

  static Future<void> loadCached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      if (saved == null || saved.trim().isEmpty) return;
      final decoded = jsonDecode(saved);
      final normalized = _normalize(decoded);
      if (!mapEquals(visibility.value, normalized)) {
        visibility.value = normalized;
      }
    } catch (e) {
      debugPrint('[AppMenuConfigService] Failed to load cached config: $e');
    }
  }

  static Future<void> applyFromPayload(Map<String, dynamic> payload) async {
    final raw = payload['menu_visibility'];
    if (raw is! Map) return;
    final normalized = _normalize(raw);
    if (!mapEquals(visibility.value, normalized)) {
      visibility.value = normalized;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(normalized));
    } catch (e) {
      debugPrint('[AppMenuConfigService] Failed to cache config: $e');
    }
  }

  static Future<void> fetchRemoteConfig() async {
    if (_isFetching) return;
    _isFetching = true;
    try {
      final uri = Uri.parse('${AppConfig.baseUrl}/check-update');
      http.Response response;
      try {
        response = await http.get(uri).timeout(const Duration(seconds: 8));
      } catch (_) {
        if (!AppConfig.isLocalUrl(uri)) rethrow;
        AppConfig.switchToProduction();
        response = await http
            .get(AppConfig.remapToActiveBaseUrl(uri))
            .timeout(const Duration(seconds: 8));
      }

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          await applyFromPayload(decoded);
        }
      }
    } catch (e) {
      debugPrint('[AppMenuConfigService] Fetch skipped: $e');
    } finally {
      _isFetching = false;
    }
  }
}
