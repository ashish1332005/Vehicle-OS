import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<dynamic> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/notifications');
      _items = res['data'] as List<dynamic>? ?? [];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _markAllRead() async {
    try {
      await ApiClient.patch('/notifications/read-all');
      await _load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('सूचनाएँ (Notifications)'),
        actions: [
          TextButton(
            onPressed: _markAllRead,
            child: const Text('सभी पढ़ें'),
          ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _items.isEmpty
              ? const EmptyState(
                  icon: Icons.notifications_none,
                  message: 'अभी कोई सूचना नहीं है।',
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final n = Map<String, dynamic>.from(_items[i] as Map);
                      final isRead = n['isRead'] == true;
                      final lat = (n['lat'] as num?)?.toDouble();
                      final lng = (n['lng'] as num?)?.toDouble();
                      final type = n['type']?.toString() ?? 'general';
                      final icon = switch (type) {
                        'timer_start' => Icons.play_circle_fill,
                        'timer_stop' => Icons.stop_circle,
                        'credit_part' => Icons.build_circle,
                        _ => Icons.notifications,
                      };
                      final color = switch (type) {
                        'timer_start' => AppColors.success,
                        'timer_stop' => AppColors.primary,
                        'credit_part' => AppColors.warning,
                        _ => AppColors.darkNavy,
                      };

                      return AppCard(
                        color: isRead ? AppColors.card : AppColors.primaryLight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(icon, color: color, size: 28),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(n['title']?.toString() ?? '',
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                      const SizedBox(height: 2),
                                      Text(n['message']?.toString() ?? '',
                                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (lat != null && lng != null) ...[
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.location_on, size: 16),
                                  label: const Text('GPS Map खोलें'),
                                  onPressed: () async {
                                    final uri = Uri.parse('https://www.google.com/maps?q=$lat,$lng');
                                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
