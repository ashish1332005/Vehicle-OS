import 'package:flutter/material.dart';
import '../../models/alert_model.dart';
import '../../models/credit_part_model.dart';
import '../../models/driver_model.dart';
import '../../models/expense_model.dart';
import '../../models/party_model.dart';
import '../../models/rent_model.dart';
import '../../models/timer_model.dart';
import '../../models/vehicle_model.dart';
import '../services/api_client.dart';
import '../services/storage_service.dart';

class AppDataProvider extends ChangeNotifier {
  bool loading = false;
  String? error;

  Map<String, dynamic> dashboardCards = {};
  List<AlertModel> alerts = [];
  List<VehicleModel> vehicles = [];
  List<PartyModel> parties = [];
  List<DriverModel> drivers = [];
  List<RentModel> rentEntries = [];
  List<ExpenseModel> expenses = [];
  List<Map<String, dynamic>> expenseCategories = [];
  List<TimerModel> timers = [];
  TimerModel? cachedActiveTimer;
  List<CreditPartModel> creditParts = [];
  List<Map<String, dynamic>> suppliers = [];

  List<TimerModel> get runningTimers => timers.where((t) => t.isActive).toList();
  List<CreditPartModel> get pendingCreditParts => creditParts.where((c) => c.isPending).toList();

  Future<void> restoreCachedActiveTimer() async {
    try {
      final raw = await StorageService.getActiveDriverTimer();
      if (raw != null) {
        final parsed = TimerModel.fromJson(raw);
        cachedActiveTimer = parsed.isActive ? parsed : null;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setActiveTimerLocal(TimerModel? timer) async {
    cachedActiveTimer = (timer != null && timer.isActive) ? timer : null;
    await StorageService.saveActiveDriverTimer(cachedActiveTimer?.toJson());
    notifyListeners();
  }

  Future<void> loadAll() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      // Load critical above-the-fold data first, then secondary modules in background
      await Future.wait([
        loadDashboard(notify: false),
        loadVehicles(notify: false),
        loadTimers(notify: false),
        loadAlerts(notify: false),
      ]);
      loading = false;
      notifyListeners();

      await Future.wait([
        loadParties(notify: false),
        loadDrivers(notify: false),
        loadRent(notify: false),
        loadExpenses(notify: false),
        loadCreditParts(notify: false),
        loadSuppliers(notify: false).catchError((_) {}),
      ]);
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Lightweight, fault-isolated loader for Driver App:
  /// Restores cached active timer FIRST so running work never disappears!
  Future<void> loadForDriver() async {
    loading = true;
    error = null;
    await restoreCachedActiveTimer();
    notifyListeners();

    bool vehiclesOk = false;
    bool timersOk = false;
    String? lastErr;

    await Future.wait([
      () async {
        try {
          await loadVehicles(notify: false);
          vehiclesOk = true;
        } catch (e) {
          lastErr = e.toString();
        }
      }(),
      () async {
        try {
          await loadTimers(notify: false);
          timersOk = true;
        } catch (e) {
          lastErr = e.toString();
        }
      }(),
      () async {
        try {
          await loadParties(notify: false);
        } catch (_) {}
      }(),
      () async {
        try {
          await loadSuppliers(notify: false);
        } catch (_) {}
      }(),
    ]);

    if (!vehiclesOk && !timersOk) {
      error = lastErr;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> loadDashboard({bool notify = true}) async {
    final res = await ApiClient.get('/dashboard');
    final data = res['data'] as Map<String, dynamic>? ?? {};
    dashboardCards = Map<String, dynamic>.from(data['cards'] as Map? ?? {});
    if (notify) notifyListeners();
  }

  Future<void> loadVehicles({bool notify = true}) async {
    final res = await ApiClient.get('/vehicles');
    vehicles = (res['data'] as List<dynamic>? ?? [])
        .map((e) => VehicleModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadParties({bool notify = true}) async {
    final res = await ApiClient.get('/parties');
    parties = (res['data'] as List<dynamic>? ?? [])
        .map((e) => PartyModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadDrivers({bool notify = true}) async {
    final res = await ApiClient.get('/drivers');
    drivers = (res['data'] as List<dynamic>? ?? [])
        .map((e) => DriverModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadRent({String? from, String? to, bool notify = true}) async {
    final query = <String, String>{};
    if (from != null) query['from'] = from;
    if (to != null) query['to'] = to;
    final res = await ApiClient.get('/rent', query: query);
    rentEntries = (res['data'] as List<dynamic>? ?? [])
        .map((e) => RentModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadExpenses({String? from, String? to, String? categoryKey, bool notify = true}) async {
    final query = <String, String>{};
    if (from != null) query['from'] = from;
    if (to != null) query['to'] = to;
    if (categoryKey != null && categoryKey.isNotEmpty) query['categoryKey'] = categoryKey;
    final results = await Future.wait([
      ApiClient.get('/expenses', query: query),
      ApiClient.get('/expenses/categories'),
    ]);
    expenses = (results[0]['data'] as List<dynamic>? ?? [])
        .map((e) => ExpenseModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expenseCategories = (results[1]['data'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadTimers({bool notify = true}) async {
    final res = await ApiClient.get('/timers');
    timers = (res['data'] as List<dynamic>? ?? [])
        .map((e) => TimerModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final activeMatches = timers.where((t) => t.isActive);
    if (activeMatches.isNotEmpty) {
      cachedActiveTimer = activeMatches.first;
      await StorageService.saveActiveDriverTimer(cachedActiveTimer!.toJson());
    } else if (cachedActiveTimer == null || !cachedActiveTimer!.id.startsWith('offline_')) {
      cachedActiveTimer = null;
      await StorageService.saveActiveDriverTimer(null);
    }
    if (notify) notifyListeners();
  }

  Future<void> loadSuppliers({bool notify = true}) async {
    final res = await ApiClient.get('/suppliers');
    suppliers = (res['data'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadCreditParts({bool notify = true}) async {
    final res = await ApiClient.get('/credit-parts');
    creditParts = (res['data'] as List<dynamic>? ?? [])
        .map((e) => CreditPartModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (notify) notifyListeners();
  }

  Future<void> loadAlerts({bool notify = true}) async {
    final res = await ApiClient.get('/alerts');
    alerts = (res['data'] as List<dynamic>? ?? [])
        .map((e) => AlertModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (notify) notifyListeners();
  }
}
