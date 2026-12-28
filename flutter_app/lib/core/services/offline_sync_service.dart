import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:uuid/uuid.dart';
import 'api_client.dart';
import 'storage_service.dart';

/// Full Offline-First Queue & Auto-Sync Engine:
/// - Stores offline timerSessions (START/BREAK/RESUME/GPS/STOP/SETTLE with original 8:00 AM timestamps),
///   creditParts (diesel/parts slips with local photo paths + GPS), expenses, rentEntries, readings, handovers.
/// - Uploads local photos first when internet returns, then syncs idempotently via /api/sync/batch (UUID clientId).
class OfflineSyncService {
  OfflineSyncService._();
  static const _uuid = Uuid();
  static bool _syncing = false;
  static StreamSubscription<List<ConnectivityResult>>? _connSub;

  static const _buckets = [
    'timerSessions',
    'rentEntries',
    'expenses',
    'creditParts',
    'readings',
    'handovers',
  ];

  static String generateClientId() => _uuid.v4();

  static void startAutoSyncListener({void Function()? onSynced}) {
    if (_connSub != null) return;
    _connSub = Connectivity().onConnectivityChanged.listen((results) async {
      final hasNet = results.any((r) => r != ConnectivityResult.none);
      if (hasNet) {
        final cnt = await pendingCount();
        if (cnt > 0) {
          final ok = await syncNow();
          if (ok) onSynced?.call();
        }
      }
    });
  }

  static Future<void> enqueue(String bucket, Map<String, dynamic> item) async {
    final queue = await StorageService.getOfflineQueue();
    final list = List<dynamic>.from(queue[bucket] as List<dynamic>? ?? []);
    item['clientId'] ??= generateClientId();
    list.add(item);
    queue[bucket] = list;
    await StorageService.saveOfflineQueue(queue);
  }

  static Future<int> pendingCount() async {
    final queue = await StorageService.getOfflineQueue();
    int total = 0;
    for (final key in _buckets) {
      total += (queue[key] as List<dynamic>? ?? []).length;
    }
    return total;
  }

  static Future<String?> _tryUploadLocalPhoto(String? path, String entityType, String entityId, String category) async {
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final up = await ApiClient.uploadFile(
        file: file,
        entityType: entityType,
        entityId: entityId,
        category: category,
      );
      return (up['data'] as Map?)?['url']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> syncNow() async {
    if (_syncing) return false;
    final count = await pendingCount();
    if (count == 0) return true;

    _syncing = true;
    try {
      final queue = await StorageService.getOfflineQueue();

      // 1. Upload pending local photos for offline timerSessions
      final timers = (queue['timerSessions'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      for (final t in timers) {
        final custPath = t['localCustomerPhotoPath']?.toString();
        if (custPath != null && custPath.isNotEmpty && (t['customerPhotoUrl'] == null)) {
          final url = await _tryUploadLocalPhoto(custPath, 'customer', t['driverId']?.toString() ?? '0', 'customer_photo');
          if (url != null) {
            t['customerPhotoUrl'] = url;
            t.remove('localCustomerPhotoPath');
          }
        }
        final meterPath = t['localMeterPhotoPath']?.toString();
        if (meterPath != null && meterPath.isNotEmpty && (t['meterPhotoUrl'] == null)) {
          final url = await _tryUploadLocalPhoto(meterPath, 'vehicle', t['vehicleId']?.toString() ?? '0', 'meter_photo');
          if (url != null) {
            t['meterPhotoUrl'] = url;
            t.remove('localMeterPhotoPath');
          }
        }
      }
      queue['timerSessions'] = timers;

      // 2. Upload pending local photos for offline diesel/parts slips
      final parts = (queue['creditParts'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      for (final cp in parts) {
        final billPath = cp['localBillPhotoPath']?.toString();
        if (billPath != null && billPath.isNotEmpty && (cp['billPhotoUrl'] == null)) {
          final url = await _tryUploadLocalPhoto(billPath, 'credit_part', cp['vehicleId']?.toString() ?? '0', 'bill');
          if (url != null) {
            cp['billPhotoUrl'] = url;
            cp.remove('localBillPhotoPath');
          }
        }
      }
      queue['creditParts'] = parts;

      // 3. Batch sync everything preserving original device timestamps!
      await ApiClient.post('/sync/batch', body: queue);
      await StorageService.saveOfflineQueue({
        'timerSessions': [],
        'rentEntries': [],
        'expenses': [],
        'creditParts': [],
        'readings': [],
        'handovers': [],
      });
      return true;
    } catch (_) {
      return false;
    } finally {
      _syncing = false;
    }
  }
}
