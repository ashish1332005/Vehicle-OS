import 'package:uuid/uuid.dart';
import 'api_client.dart';
import 'storage_service.dart';

/// Stores offline entries locally and syncs them idempotently with /api/sync/batch
/// once network returns. Uses UUID `clientId` to prevent duplicates.
class OfflineSyncService {
  OfflineSyncService._();
  static const _uuid = Uuid();

  static String generateClientId() => _uuid.v4();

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
    for (final key in ['rentEntries', 'expenses', 'creditParts', 'readings']) {
      total += (queue[key] as List<dynamic>? ?? []).length;
    }
    return total;
  }

  static Future<bool> syncNow() async {
    final queue = await StorageService.getOfflineQueue();
    final count = await pendingCount();
    if (count == 0) return true;

    try {
      await ApiClient.post('/sync/batch', body: queue);
      await StorageService.saveOfflineQueue({
        'rentEntries': [],
        'expenses': [],
        'creditParts': [],
        'readings': [],
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
