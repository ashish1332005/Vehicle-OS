import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Handles biometric / fingerprint authentication for quick Driver & Admin entry.
class BiometricService {
  BiometricService._();
  static final LocalAuthentication _auth = LocalAuthentication();
  static const _bioEnabledKey = 'biometric_login_enabled';
  static const _bioIdKey = 'biometric_identifier';
  static const _bioPassKey = 'biometric_secret';

  static Future<bool> isAvailable() => isSupported();

  static Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      return canCheck || isSupported;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticate({String reason = 'फिंगरप्रिंट से ऐप में प्रवेश करें'}) async {
    if (kIsWeb) return false;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  static Future<void> saveCredentialsForBiometric(String identifier, String password) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bioEnabledKey, true);
    await prefs.setString(_bioIdKey, identifier);
    await prefs.setString(_bioPassKey, password);
  }

  static Future<Map<String, String>?> getSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_bioEnabledKey) ?? false)) return null;
    final id = prefs.getString(_bioIdKey);
    final pass = prefs.getString(_bioPassKey);
    if (id == null || pass == null || id.isEmpty || pass.isEmpty) return null;
    return {'identifier': id, 'password': pass};
  }

  static Future<bool> hasSavedBiometric() async {
    final creds = await getSavedCredentials();
    return creds != null;
  }
}
