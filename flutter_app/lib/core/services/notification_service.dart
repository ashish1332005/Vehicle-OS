import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/timer_model.dart';
import 'api_client.dart';

/// Handles real Android mobile tray & lock-screen notifications:
/// 1. Driver Ongoing Work Banner with Pause/Resume & STOP action buttons right on Lock Screen!
/// 2. Admin High-Priority Alert Notifications for Work Start/Stop, Bill Settled (Cash/UPI/Udhaar),
///    Discounts, Diesel Slips, and Cash Handovers!
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static const int _driverBannerId = 7001;
  static const String _seenIdsKey = 'seen_admin_notification_ids';

  /// Callback invoked when Driver taps an action button on the lock-screen banner.
  /// actionId is 'toggle_break' or 'stop_work'; payload is timerId.
  static void Function(String actionId, String? timerId)? onDriverAction;

  static Future<void> init() async {
    if (kIsWeb || _initialized) return;
    try {
      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final actionId = response.actionId;
          if (actionId != null && actionId.isNotEmpty) {
            onDriverAction?.call(actionId, response.payload);
          }
        },
      );
      final androidImpl =
          _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      _initialized = true;
    } catch (_) {}
  }

  static String _formatIst(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  /// Persistent lock-screen banner for Driver while a job is running/paused.
  static Future<void> showDriverWorkBanner(TimerModel timer) async {
    if (kIsWeb) return;
    await init();
    try {
      final isPaused = timer.isPaused;
      final cust = (timer.customerName?.isNotEmpty == true)
          ? timer.customerName!
          : (timer.partyName ?? 'ग्राहक');
      final started = _formatIst(timer.startTime);

      final details = AndroidNotificationDetails(
        'vehicle_os_driver_work',
        'Driver Active Work',
        channelDescription: 'चालू काम और लॉक स्क्रीन कंट्रोल (ब्रेक / बंद करें)',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        visibility: NotificationVisibility.public,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            'toggle_break',
            isPaused ? '▶ फिर शुरू करें' : '⏸ ब्रेक लें',
            showsUserInterface: true,
          ),
          const AndroidNotificationAction(
            'stop_work',
            '■ काम बंद करें (STOP)',
            showsUserInterface: true,
          ),
        ],
      );

      await _plugin.show(
        _driverBannerId,
        '🚜 ${timer.vehicleName} — ${isPaused ? 'ब्रेक चालू है' : 'काम चालू है'}',
        '$cust • शुरू: $started • GPS लाइव',
        NotificationDetails(android: details),
        payload: timer.id,
      );
    } catch (_) {}
  }

  static Future<void> clearDriverWorkBanner() async {
    try {
      await _plugin.cancel(_driverBannerId);
    } catch (_) {}
  }

  /// High-priority system tray notification on Admin's phone with sound & lock-screen preview.
  static Future<void> showAdminAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    await init();
    try {
      const details = AndroidNotificationDetails(
        'vehicle_os_admin_alerts',
        'Vehicle OS Admin Alerts',
        channelDescription: 'बिल, पेमेंट, डीज़ल पर्ची और काम शुरू/बंद की सूचनाएं',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
      );
      await _plugin.show(id, title, body, const NotificationDetails(android: details));
    } catch (_) {}
  }

  /// Polls backend unread notifications and pops real Android alerts for newly arrived items.
  static Future<int> pollAdminNotifications() async {
    await init();
    try {
      final res = await ApiClient.get('/notifications', query: {'limit': '15'});
      final rows = (res['data'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final unreadCount = (res['unreadCount'] as num?)?.toInt() ?? 0;

      final prefs = await SharedPreferences.getInstance();
      final rawSeen = prefs.getString(_seenIdsKey);
      final seenSet = rawSeen != null
          ? Set<String>.from(jsonDecode(rawSeen) as List<dynamic>)
          : <String>{};

      // First run after install: seed existing IDs without flooding phone with old history
      if (rawSeen == null) {
        for (final r in rows) {
          final id = r['id']?.toString();
          if (id != null && id.isNotEmpty) seenSet.add(id);
        }
        await prefs.setString(_seenIdsKey, jsonEncode(seenSet.take(60).toList()));
        return unreadCount;
      }

      bool changed = false;
      for (final r in rows.reversed) {
        final id = r['id']?.toString() ?? '';
        final isRead = r['isRead'] == true;
        if (id.isEmpty || isRead || seenSet.contains(id)) continue;

        seenSet.add(id);
        changed = true;
        await showAdminAlert(
          id: id.hashCode & 0x7fffffff,
          title: r['title']?.toString() ?? 'Vehicle OS अपडेट',
          body: r['message']?.toString() ?? '',
        );
      }

      if (changed) {
        final trimmed = seenSet.toList();
        final kept = trimmed.length > 80 ? trimmed.sublist(trimmed.length - 80) : trimmed;
        await prefs.setString(_seenIdsKey, jsonEncode(kept));
      }
      return unreadCount;
    } catch (_) {
      return 0;
    }
  }
}
