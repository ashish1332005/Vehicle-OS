import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class StorageService {
  static const _tokenKey = 'auth_token';
  static const _userKey = 'auth_user';
  static const _langKey = 'app_language';
  static const _offlineQueueKey = 'offline_sync_queue';
  static const _activeDriverTimerKey = 'active_driver_timer';

  static Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  static Future<void> saveUser(Map<String, dynamic> userJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(userJson));
  }

  static Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_userKey);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  static Future<void> saveLanguage(String lang) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_langKey, lang);
  }

  static Future<String> getLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_langKey) ?? 'hi';
  }

  static Future<void> clearAuth() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
  }

  /// Full session cleanup on Logout (prevents data leak on shared phones between drivers/admins)
  static Future<void> clearAllSessionData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
    await prefs.remove(_activeDriverTimerKey);
    await prefs.remove(_offlineQueueKey);
    await prefs.remove('offline_business_cache');
    await prefs.remove('biometric_login_enabled');
    await prefs.remove('biometric_identifier');
    await prefs.remove('biometric_secret');
    final keys = prefs.getKeys().where((k) => k.startsWith('offline_cache_')).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  }

  static Future<void> saveOfflineQueue(Map<String, dynamic> queue) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_offlineQueueKey, jsonEncode(queue));
  }

  static Future<Map<String, dynamic>> getOfflineQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_offlineQueueKey);
    if (raw == null) {
      return {
        'timerSessions': [],
        'rentEntries': [],
        'expenses': [],
        'creditParts': [],
        'readings': [],
        'handovers': [],
        'receipts': [],
      };
    }
    final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    decoded.putIfAbsent('timerSessions', () => []);
    decoded.putIfAbsent('rentEntries', () => []);
    decoded.putIfAbsent('expenses', () => []);
    decoded.putIfAbsent('creditParts', () => []);
    decoded.putIfAbsent('readings', () => []);
    decoded.putIfAbsent('handovers', () => []);
    decoded.putIfAbsent('receipts', () => []);
    return decoded;
  }

  static Future<void> saveBusinessCache(Map<String, String> map) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('offline_business_cache', jsonEncode(map));
  }

  static Future<Map<String, String>> getBusinessCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('offline_business_cache');
    if (raw == null) return {};
    final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    return decoded.map((k, v) => MapEntry(k, v?.toString() ?? ''));
  }

  static Future<void> saveOfflineCache(String key, List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('offline_cache_$key', jsonEncode(items));
  }

  static Future<List<Map<String, dynamic>>> getOfflineCache(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('offline_cache_$key');
    if (raw == null) return [];
    return (jsonDecode(raw) as List<dynamic>)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<void> saveActiveDriverTimer(Map<String, dynamic>? timer) async {
    final prefs = await SharedPreferences.getInstance();
    if (timer == null) {
      await prefs.remove(_activeDriverTimerKey);
    } else {
      await prefs.setString(_activeDriverTimerKey, jsonEncode(timer));
    }
  }

  static Future<Map<String, dynamic>?> getActiveDriverTimer() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_activeDriverTimerKey);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }
}
