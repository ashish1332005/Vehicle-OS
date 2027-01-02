import 'package:flutter/material.dart';
import '../../models/user_model.dart';
import '../localization/app_strings.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';

class AuthProvider extends ChangeNotifier {
  UserModel? _user;
  String _language = 'hi';
  bool _initialized = false;
  bool _loading = false;
  String? _error;

  UserModel? get user => _user;
  String get language => _language;
  AppStrings get strings => AppStrings(_language);
  bool get initialized => _initialized;
  bool get loading => _loading;
  bool get isAuthenticated => _user != null;
  String? get error => _error;

  Future<void> init() async {
    ApiClient.onUnauthorized = () async {
      if (_user != null) {
        await logout();
      }
    };
    _language = await StorageService.getLanguage();
    final savedUser = await StorageService.getUser();
    final token = await StorageService.getToken();
    if (savedUser != null && token != null && token.isNotEmpty) {
      _user = UserModel.fromJson(savedUser);
      _language = _user!.language;
    }
    _initialized = true;
    notifyListeners();
  }

  Future<bool> login(String identifier, String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final res = await ApiClient.post('/auth/login', body: {
        'identifier': identifier.trim(),
        'password': password,
      });
      final token = res['token']?.toString() ?? '';
      final userJson = Map<String, dynamic>.from(res['user'] as Map);
      await StorageService.saveToken(token);
      await StorageService.saveUser(userJson);
      _user = UserModel.fromJson(userJson);
      _language = _user!.language == 'en' ? 'en' : 'hi';
      await StorageService.saveLanguage(_language);
      _loading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      _loading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> setUser(UserModel updated) async {
    _user = updated;
    await StorageService.saveUser(updated.toJson());
    notifyListeners();
  }

  Future<void> setLanguage(String lang) async {
    _language = lang;
    await StorageService.saveLanguage(lang);
    notifyListeners();
    if (_user != null) {
      try {
        await ApiClient.patch('/auth/language', body: {'language': lang});
      } catch (_) {}
    }
  }

  Future<void> logout() async {
    try {
      await LocationService.stopBackgroundTracking();
    } catch (_) {}
    try {
      await NotificationService.clearDriverWorkBanner();
    } catch (_) {}
    await StorageService.clearAllSessionData();
    _user = null;
    _error = null;
    notifyListeners();
  }
}
