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
  List<CreditPartModel> creditParts = [];

  List<TimerModel> get runningTimers => timers.where((t) => t.isRunning).toList();
  List<CreditPartModel> get pendingCreditParts => creditParts.where((c) => c.isPending).toList();

  Future<void> loadAll() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await Future.wait([
        loadDashboard(),
        loadVehicles(),
        loadParties(),
        loadDrivers(),
        loadRent(),
        loadExpenses(),
        loadTimers(),
        loadCreditParts(),
        loadAlerts(),
      ]);
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> loadDashboard() async {
    final res = await ApiClient.get('/dashboard');
    final data = res['data'] as Map<String, dynamic>? ?? {};
    dashboardCards = Map<String, dynamic>.from(data['cards'] as Map? ?? {});
    notifyListeners();
  }

  Future<void> loadVehicles() async {
    final res = await ApiClient.get('/vehicles');
    vehicles = (res['data'] as List<dynamic>? ?? [])
        .map((e) => VehicleModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> loadParties() async {
    final res = await ApiClient.get('/parties');
    parties = (res['data'] as List<dynamic>? ?? [])
        .map((e) => PartyModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> loadDrivers() async {
    final res = await ApiClient.get('/drivers');
    drivers = (res['data'] as List<dynamic>? ?? [])
        .map((e) => DriverModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> loadRent({String? from, String? to}) async {
    final query = <String, String>{};
    if (from != null) query['from'] = from;
    if (to != null) query['to'] = to;
    final res = await ApiClient.get('/rent', query: query);
    rentEntries = (res['data'] as List<dynamic>? ?? [])
        .map((e) => RentModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> loadExpenses({String? from, String? to, String? categoryKey}) async {
    final query = <String, String>{};
    if (from != null) query['from'] = from;
    if (to != null) query['to'] = to;
    if (categoryKey != null && categoryKey.isNotEmpty) query['categoryKey'] = categoryKey;
    final res = await ApiClient.get('/expenses', query: query);
    expenses = (res['data'] as List<dynamic>? ?? [])
        .map((e) => ExpenseModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final catRes = await ApiClient.get('/expenses/categories');
    expenseCategories = (catRes['data'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    notifyListeners();
  }

  Future<void> loadTimers() async {
    final res = await ApiClient.get('/timers');
    timers = (res['data'] as List<dynamic>? ?? [])
        .map((e) => TimerModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> loadCreditParts() async {
    final res = await ApiClient.get('/credit-parts');
    creditParts = (res['data'] as List<dynamic>? ?? [])
        .map((e) => CreditPartModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> loadAlerts() async {
    final res = await ApiClient.get('/alerts');
    alerts = (res['data'] as List<dynamic>? ?? [])
        .map((e) => AlertModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }
}
