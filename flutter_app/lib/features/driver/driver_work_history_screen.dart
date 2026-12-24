import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';

/// Driver Calendar Work History — STRICT FINANCIAL PRIVACY:
/// Driver sees ONLY date, customer name, vehicle, time (H ঘं M मि), trips.
/// ZERO money / rate / ₹ amount is ever shown to the driver!
class DriverWorkHistoryScreen extends StatefulWidget {
  const DriverWorkHistoryScreen({super.key});

  @override
  State<DriverWorkHistoryScreen> createState() => _DriverWorkHistoryScreenState();
}

class _DriverWorkHistoryScreenState extends State<DriverWorkHistoryScreen> {
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  String _selectedDate = DateFormat('yyyy-MM-dd').format(DateTime.now());

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() {
      _month = DateFormat('yyyy-MM').format(next);
      _selectedDate = '$_month-01';
    });
  }

  String _istDateOf(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso.length >= 10 ? iso.substring(0, 10) : '';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return '${ist.year}-${ist.month.toString().padLeft(2, '0')}-${ist.day.toString().padLeft(2, '0')}';
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final driverId = context.watch<AuthProvider>().user?.driverId;
    final myTimers = data.timers
        .where((t) => driverId == null || t.driverId == driverId)
        .toList();

    final workedDates = <String>{};
    for (final t in myTimers) {
      workedDates.add(_istDateOf(t.startTime));
    }

    final dayTimers = myTimers.where((t) => _istDateOf(t.startTime) == _selectedDate).toList();
    final dt = DateTime.parse('$_month-01');
    final daysInMonth = DateTime(dt.year, dt.month + 1, 0).day;

    return RefreshIndicator(
      onRefresh: () => data.loadTimers(),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
                Text(DateFormat('MMMM yyyy').format(dt),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate(daysInMonth, (i) {
                final day = i + 1;
                final dStr = '$_month-${day.toString().padLeft(2, '0')}';
                final worked = workedDates.contains(dStr);
                final selected = dStr == _selectedDate;
                return InkWell(
                  onTap: () => setState(() => _selectedDate = dStr),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.darkNavy
                          : worked
                              ? AppColors.primary
                              : AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: selected ? AppColors.darkNavy : AppColors.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: selected
                            ? Colors.white
                            : worked
                                ? AppColors.darkNavy
                                : AppColors.textSecondary,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 14),
          Text('$_selectedDate का काम (${dayTimers.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (dayTimers.isEmpty)
            const AppCard(child: Text('इस तारीख को कोई काम दर्ज नहीं है।'))
          else
            ...dayTimers.map((t) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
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
                            t.isRunning ? Icons.play_arrow_rounded : Icons.check_circle,
                            color: t.isRunning ? AppColors.success : AppColors.primaryDark,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.vehicleName,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                              Text('ग्राहक: ${t.partyName ?? "-"}',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              Text(
                                '${_formatIstTime(t.startTime)} → ${t.isRunning ? "चल रहा है" : _formatIstTime(t.endTime)}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.darkNavy,
                                ),
                              ),
                              Text(
                                'कुल: ${t.isRunning ? "चल रहा है" : t.formattedDuration} • फेरे: ${t.tripsCount}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        t.isRunning ? StatusBadge.success('चालू') : StatusBadge.info('पूरा'),
                      ],
                    ),
                  ),
                )),
        ],
      ),
    );
  }
}
