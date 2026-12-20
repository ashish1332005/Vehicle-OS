import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final Map<String, String> _statuses = {};
  final String _today = DateFormat('yyyy-MM-dd').format(DateTime.now());
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  bool _saving = false;

  void _setAll(String status) {
    final drivers = context.read<AppDataProvider>().drivers;
    setState(() {
      for (final d in drivers) {
        _statuses[d.id] = status;
      }
    });
  }

  Future<void> _showCalendar(String driverId, String driverName) async {
    try {
      final res = await ApiClient.get('/drivers/attendance/calendar', query: {'month': _month});
      final list = res['data'] as List<dynamic>? ?? [];
      final matches = list
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((e) => e['driverId']?.toString() == driverId);
      final driverCal = matches.isEmpty ? null : matches.first;
      final days = Map<String, dynamic>.from((driverCal?['days'] as Map?) ?? {});
      final summary = Map<String, dynamic>.from((driverCal?['summary'] as Map?) ?? {});

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('$driverName — कैलेंडर ($_month)'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Full: ${summary['full'] ?? 0}  •  Half: ${summary['half'] ?? 0}  •  Absent: ${summary['absent'] ?? 0}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: days.entries.map((e) {
                    final dayNum = e.key.split('-').last;
                    final status = e.value?.toString();
                    final bg = switch (status) {
                      'full' => AppColors.success,
                      'half' => AppColors.warning,
                      'absent' => AppColors.danger,
                      _ => AppColors.background,
                    };
                    final fg = status != null ? Colors.white : AppColors.textSecondary;
                    return Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      alignment: Alignment.center,
                      child: Text(dayNum, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12)),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('बंद करें')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _saveBulk() async {
    final drivers = context.read<AppDataProvider>().drivers;
    if (drivers.isEmpty) return;
    setState(() => _saving = true);
    try {
      final records = drivers
          .map((d) => {
                'driverId': d.id,
                'status': _statuses[d.id] ?? 'full',
              })
          .toList();
      await ApiClient.post('/drivers/attendance/bulk', body: {
        'date': _today,
        'records': records,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('सभी ड्राइवरों की हाज़िरी सेव हो गई!'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final drivers = context.watch<AppDataProvider>().drivers;
    return Scaffold(
      appBar: AppBar(title: Text('बल्क हाज़िरी ($_today)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // One-Click Bulk Actions Bar
          AppCard(
            color: AppColors.primaryLight,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('एक क्लिक में सभी मार्क करें (Bulk Action):',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          minimumSize: const Size(0, 42),
                        ),
                        onPressed: () => _setAll('full'),
                        child: const Text('All Full', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.warning,
                          minimumSize: const Size(0, 42),
                        ),
                        onPressed: () => _setAll('half'),
                        child: const Text('All Half', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.danger,
                          minimumSize: const Size(0, 42),
                        ),
                        onPressed: () => _setAll('absent'),
                        child: const Text('All Absent', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...drivers.map((d) {
            final current = _statuses[d.id] ?? 'full';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(d.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                          icon: const Icon(Icons.calendar_month, size: 16),
                          label: const Text('Calendar', style: TextStyle(fontSize: 12)),
                          onPressed: () => _showCalendar(d.id, d.name),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _StatusChip('Full', 'full', current, AppColors.success,
                            () => setState(() => _statuses[d.id] = 'full')),
                        const SizedBox(width: 8),
                        _StatusChip('Half', 'half', current, AppColors.warning,
                            () => setState(() => _statuses[d.id] = 'half')),
                        const SizedBox(width: 8),
                        _StatusChip('Absent', 'absent', current, AppColors.danger,
                            () => setState(() => _statuses[d.id] = 'absent')),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            icon: const Icon(Icons.save),
            label: Text(_saving ? 'सेव हो रहा है...' : 'सभी हाज़िरी सेव करें'),
            onPressed: _saving ? null : _saveBulk,
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final String value;
  final String current;
  final Color color;
  final VoidCallback onTap;

  const _StatusChip(this.label, this.value, this.current, this.color, this.onTap);

  @override
  Widget build(BuildContext context) {
    final selected = value == current;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? color : AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? color : AppColors.border),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppColors.text,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
