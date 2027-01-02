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
    final prevId = cachedActiveTimer?.id;
    cachedActiveTimer = (timer != null && timer.isActive) ? timer : null;
    if (timer != null) {
      final idx = timers.indexWhere((t) => t.id == timer.id);
      if (idx >= 0) {
        timers[idx] = timer;
      } else if (timer.isActive) {
        timers.insert(0, timer);
      }
    } else if (prevId != null) {
      // Remove stopped timer from active running list immediately so UI never shows stale running state offline!
      timers.removeWhere((t) => t.id == prevId && t.isActive);
    }
    await StorageService.saveActiveDriverTimer(cachedActiveTimer?.toJson());
    notifyListeners();
  }

  void clearAll() {
    loading = false;
    error = null;
    dashboardCards = {};
    alerts = [];
    vehicles = [];
    parties = [];
    drivers = [];
    rentEntries = [];
    expenses = [];
    expenseCategories = [];
    timers = [];
    cachedActiveTimer = null;
    creditParts = [];
    suppliers = [];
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

  /// Lightweight, fault-isolated, Offline-First loader for Driver App:
  /// Restores cached active timer + vehicles + parties + suppliers + timers FIRST!
  Future<void> loadForDriver() async {
    loading = true;
    error = null;
    await restoreCachedActiveTimer();
    try {
      if (vehicles.isEmpty) {
        final cv = await StorageService.getOfflineCache('vehicles');
        if (cv.isNotEmpty) vehicles = cv.map(VehicleModel.fromJson).toList();
      }
      if (parties.isEmpty) {
        final cp = await StorageService.getOfflineCache('parties');
        if (cp.isNotEmpty) parties = cp.map(PartyModel.fromJson).toList();
      }
      if (suppliers.isEmpty) {
        final cs = await StorageService.getOfflineCache('suppliers');
        if (cs.isNotEmpty) suppliers = cs;
      }
      if (timers.isEmpty) {
        final ct = await StorageService.getOfflineCache('timers');
        if (ct.isNotEmpty) timers = ct.map(TimerModel.fromJson).toList();
      }
    } catch (_) {}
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
    final raw = (res['data'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    vehicles = raw.map(VehicleModel.fromJson).toList();
    await StorageService.saveOfflineCache('vehicles', raw);
    if (notify) notifyListeners();
  }

  Future<void> loadParties({bool notify = true}) async {
    final res = await ApiClient.get('/parties');
    final raw = (res['data'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    parties = raw.map(PartyModel.fromJson).toList();
    await StorageService.saveOfflineCache('parties', raw);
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
    final raw = (res['data'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    timers = raw.map(TimerModel.fromJson).toList();
    await StorageService.saveOfflineCache('timers', raw);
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
    await StorageService.saveOfflineCache('suppliers', suppliers);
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
