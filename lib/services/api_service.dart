import 'dart:convert';
import 'dart:io'; // 👈 เพิ่มตัวนี้เพื่อเช็ค Platform.isAndroid
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants.dart';
import 'auth_service.dart';

class ApiService {
  static Future<Map<String, String>> _getHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    var token = prefs.getString('auth_token');

    // ตรวจสอบความสดของ Token ล่วงหน้า หากใกล้หมดอายุ ให้แอบต่ออายุเงียบๆ ก่อนยิง
    if (AuthService.isTokenExpired(token)) {
      final ok = await AuthService.tryRefreshToken();
      if (ok) {
        token = prefs.getString('auth_token');
      }
    }

    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  // ==================================================
  // 🔔 ให้ Flutter ยิงกลับไปที่ API Next.js ตามเดิมครับ
  // ==================================================
  static Future<void> updateFcmToken(String fcmToken) async {
    try {
      final url = Uri.parse('${AppConfig.baseUrl}/profile/fcm');

      final response = await patch(
        url,
        body: jsonEncode({
          'fcm_token': fcmToken,
          'device_type': Platform.isAndroid ? 'android' : 'ios',
        }),
      );

      if (isSuccessfulFcmUpdateResponse(response)) {
        print("🚀 [ApiService] อัปเดต FCM Token ผ่าน API สำเร็จ!");
        print("📦 [ApiService] Response body: ${response.body}");
      } else {
        print("❌ [ApiService] อัปเดต FCM Token พลาด: ${response.statusCode}");
        print("📦 [ApiService] Response body: ${response.body}");
      }
    } catch (e) {
      print("❌ [ApiService] Error: $e");
    }
  }

  static bool isSuccessfulFcmUpdateResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return true;
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded['success'] == true ||
            decoded['ok'] == true ||
            decoded['status'] == 'success';
      }
    } catch (_) {}

    return false;
  }

  // --- Method อื่นๆ (get, post, put, patch) คงเดิมไว้ครับ ---

  // --- In-Memory Caches ---
  static http.Response? _pipelineCache;
  static http.Response? _companiesCache;
  static http.Response? _projectsCache;
  static http.Response? _projectTypesCache;
  static http.Response? _categoriesCache;

  static void clearCache() {
    _pipelineCache = null;
    _companiesCache = null;
    _projectsCache = null;
    _projectTypesCache = null;
    _categoriesCache = null;
  }

  static Future<http.Response> getPipeline({
    String? userId,
    double? lat,
    double? lng,
    String? mode,
  }) async {
    final bool hasGps = lat != null && lng != null;
    final bool hasMode = mode != null && mode.isNotEmpty;
    if (userId == null && !hasGps && !hasMode && _pipelineCache != null) {
      return _pipelineCache!;
    }
    final params = <String, String>{};
    if (userId != null && userId.isNotEmpty) {
      params['user_id'] = userId;
    }
    if (hasGps) {
      params['lat'] = lat.toStringAsFixed(5);
      params['lng'] = lng.toStringAsFixed(5);
    }
    if (hasMode) {
      params['mode'] = mode;
    }
    final query = params.isEmpty
        ? ''
        : '?${params.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final url = Uri.parse('${AppConfig.baseUrl}/profile/pipeline$query');
    final res = await get(url);
    if (userId == null && !hasGps && !hasMode && res.statusCode == 200) {
      _pipelineCache = res;
    }
    return res;
  }

  static Future<http.Response> getVisitPlanProjectHistory({
    required String companyId,
    String? userId,
  }) async {
    final params = <String, String>{'company_id': companyId};
    if (userId != null && userId.isNotEmpty) params['user_id'] = userId;
    final query = params.entries
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');
    return await get(
      Uri.parse(
        '${AppConfig.baseUrl}/profile/visit-plans/project-history?$query',
      ),
    );
  }

  static Future<http.Response> getVisitPlans() async {
    final url = Uri.parse('${AppConfig.baseUrl}/profile/visit-plans');
    return await get(url);
  }

  static Future<http.Response> getCompanies({String? query}) async {
    if (query == null || query.isEmpty) {
      if (_companiesCache != null) return _companiesCache!;
      final url = Uri.parse('${AppConfig.baseUrl}/companies');
      final res = await get(url);
      if (res.statusCode == 200) _companiesCache = res;
      return res;
    }
    final url = Uri.parse('${AppConfig.baseUrl}/companies?q=$query');
    return await get(url);
  }

  static Future<http.Response> getProjects({String? query}) async {
    if (query == null || query.isEmpty) {
      if (_projectsCache != null) return _projectsCache!;
      final url = Uri.parse('${AppConfig.baseUrl}/projects');
      final res = await get(url);
      if (res.statusCode == 200) _projectsCache = res;
      return res;
    }
    final url = Uri.parse('${AppConfig.baseUrl}/projects?q=$query');
    return await get(url);
  }

  static Future<http.Response> getProjectTypes() async {
    if (_projectTypesCache != null) return _projectTypesCache!;
    final url = Uri.parse('${AppConfig.baseUrl}/project-types');
    final res = await get(url);
    if (res.statusCode == 200) _projectTypesCache = res;
    return res;
  }

  static Future<http.Response> getCategories() async {
    if (_categoriesCache != null) return _categoriesCache!;
    final url = Uri.parse('${AppConfig.baseUrl}/categories');
    final res = await get(url);
    if (res.statusCode == 200) _categoriesCache = res;
    return res;
  }

  static Future<http.Response> getUsers() async {
    final url = Uri.parse('${AppConfig.baseUrl}/users');
    return await get(url);
  }

  // 🌟 12-Week Visit Planner Board APIs
  static Future<http.Response> getWeeklyVisitPlansBoard({
    DateTime? startDate,
    DateTime? endDate,
    String? assignedTo,
  }) async {
    final query = <String, String>{
      if (startDate != null)
        'start_date': startDate.toIso8601String().substring(0, 10),
      if (endDate != null)
        'end_date': endDate.toIso8601String().substring(0, 10),
      if (assignedTo != null && assignedTo.isNotEmpty)
        'assigned_to': assignedTo,
    };
    final base = Uri.parse('${AppConfig.baseUrl}/visit-plans');
    final url = query.isEmpty ? base : base.replace(queryParameters: query);
    return await get(url);
  }

  static Future<http.Response> getRepeatedVisits() async {
    final url = Uri.parse('${AppConfig.baseUrl}/repeated-visits');
    return await get(url);
  }

  static Future<http.Response> addVisitPlan(Map<String, dynamic> body) async {
    final url = Uri.parse('${AppConfig.baseUrl}/visit-plans');
    return await post(url, body: jsonEncode(body));
  }

  static Future<http.Response> deleteVisitPlan(String id) async {
    final url = Uri.parse('${AppConfig.baseUrl}/visit-plans?id=$id');
    return await delete(url);
  }

  static Future<http.Response> delete(Uri uri) async {
    var headers = await _getHeaders();
    http.Response response;
    try {
      response = await http.delete(uri, headers: headers);
    } on SocketException catch (_) {
      if (AppConfig.isLocalUrl(uri)) {
        AppConfig.switchToProduction();
        final failoverUri = AppConfig.remapToActiveBaseUrl(uri);
        headers = await _getHeaders();
        response = await http.delete(failoverUri, headers: headers);
      } else {
        rethrow;
      }
    }
    if (response.statusCode == 401) {
      bool refreshed = await AuthService.tryRefreshToken();
      if (refreshed) {
        headers = await _getHeaders();
        final activeUri = AppConfig.remapToActiveBaseUrl(uri);
        response = await http.delete(activeUri, headers: headers);
      }
    }
    return response;
  }

  static Future<Object?> _patchBodyToken(Object? body) async {
    if (body is String) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded.containsKey('token')) {
          final prefs = await SharedPreferences.getInstance();
          final newToken = prefs.getString('auth_token');
          if (newToken != null && newToken.isNotEmpty) {
            decoded['token'] = newToken;
            return jsonEncode(decoded);
          }
        }
      } catch (_) {}
    }
    return body;
  }

  static Future<http.Response> put(Uri uri, {Object? body}) async {
    var headers = await _getHeaders();
    http.Response response;
    try {
      response = await http.put(uri, headers: headers, body: body);
    } on SocketException catch (_) {
      if (AppConfig.isLocalUrl(uri)) {
        AppConfig.switchToProduction();
        final failoverUri = AppConfig.remapToActiveBaseUrl(uri);
        headers = await _getHeaders();
        final retryBody = await _patchBodyToken(body);
        response = await http.put(failoverUri, headers: headers, body: retryBody);
      } else {
        rethrow;
      }
    }
    if (response.statusCode == 401) {
      bool refreshed = await AuthService.tryRefreshToken();
      if (refreshed) {
        headers = await _getHeaders();
        final activeUri = AppConfig.remapToActiveBaseUrl(uri);
        final retryBody = await _patchBodyToken(body);
        response = await http.put(activeUri, headers: headers, body: retryBody);
      }
    }
    return response;
  }

  static Future<http.Response> get(Uri uri) async {
    var headers = await _getHeaders();
    http.Response response;
    try {
      response = await http.get(uri, headers: headers);
    } on SocketException catch (_) {
      if (AppConfig.isLocalUrl(uri)) {
        AppConfig.switchToProduction();
        final failoverUri = AppConfig.remapToActiveBaseUrl(uri);
        headers = await _getHeaders();
        response = await http.get(failoverUri, headers: headers);
      } else {
        rethrow;
      }
    }
    if (response.statusCode == 401) {
      bool refreshed = await AuthService.tryRefreshToken();
      if (refreshed) {
        headers = await _getHeaders();
        final activeUri = AppConfig.remapToActiveBaseUrl(uri);
        response = await http.get(activeUri, headers: headers);
      }
    }
    return response;
  }

  static Future<http.Response> post(Uri uri, {Object? body}) async {
    var headers = await _getHeaders();
    http.Response response;
    try {
      response = await http.post(uri, headers: headers, body: body);
    } on SocketException catch (_) {
      if (AppConfig.isLocalUrl(uri)) {
        AppConfig.switchToProduction();
        final failoverUri = AppConfig.remapToActiveBaseUrl(uri);
        headers = await _getHeaders();
        final retryBody = await _patchBodyToken(body);
        response = await http.post(failoverUri, headers: headers, body: retryBody);
      } else {
        rethrow;
      }
    }
    if (response.statusCode == 401) {
      bool refreshed = await AuthService.tryRefreshToken();
      if (refreshed) {
        headers = await _getHeaders();
        final activeUri = AppConfig.remapToActiveBaseUrl(uri);
        final retryBody = await _patchBodyToken(body);
        response = await http.post(activeUri, headers: headers, body: retryBody);
      }
    }
    return response;
  }

  static Future<http.Response> patch(Uri uri, {Object? body}) async {
    var headers = await _getHeaders();
    http.Response response;
    try {
      response = await http.patch(uri, headers: headers, body: body);
    } on SocketException catch (_) {
      if (AppConfig.isLocalUrl(uri)) {
        AppConfig.switchToProduction();
        final failoverUri = AppConfig.remapToActiveBaseUrl(uri);
        headers = await _getHeaders();
        final retryBody = await _patchBodyToken(body);
        response = await http.patch(failoverUri, headers: headers, body: retryBody);
      } else {
        rethrow;
      }
    }
    if (response.statusCode == 401) {
      bool refreshed = await AuthService.tryRefreshToken();
      if (refreshed) {
        headers = await _getHeaders();
        final activeUri = AppConfig.remapToActiveBaseUrl(uri);
        final retryBody = await _patchBodyToken(body);
        response = await http.patch(activeUri, headers: headers, body: retryBody);
      }
    }
    return response;
  }

  static Future<http.Response> triggerDailySummaryCron() async {
    final url = Uri.parse('${AppConfig.baseUrl}/cron/daily-summary');
    return await get(url); // get() already handles headers and token
  }
}
