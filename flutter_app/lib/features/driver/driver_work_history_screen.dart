import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/status_badge.dart';

class DriverWorkHistoryScreen extends StatelessWidget {
  const DriverWorkHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final timers = data.timers;

    if (timers.isEmpty) {
      return const EmptyState(
        icon: Icons.history,
        message: 'अभी कोई काम का रिकॉर्ड नहीं है।',
      );
    }

    return RefreshIndicator(
      onRefresh: () => data.loadTimers(),
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: timers.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final t = timers[i];
          return AppCard(
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: t.isRunning ? AppColors.successLight : AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    t.isRunning ? Icons.play_arrow : Icons.check_circle,
                    color: t.isRunning ? AppColors.success : AppColors.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.vehicleName,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                        'शुरू: ${t.startTime.length >= 16 ? t.startTime.substring(0, 16).replaceAll('T', ' ') : t.startTime}',
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                      Text(
                        'कुल समय: ${t.isRunning ? "चल रहा है" : t.formattedDuration} • फेरे: ${t.tripsCount}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                t.isRunning
                    ? StatusBadge.success('चालू')
                    : StatusBadge.info('पूरा'),
              ],
            ),
          );
        },
      ),
    );
  }
}
