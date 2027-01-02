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
  String _selectedDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDateAttendance(_selectedDate));
  }

  Future<void> _loadDateAttendance(String dateStr) async {
    try {
      final m = dateStr.substring(0, 7);
      final res = await ApiClient.get('/drivers/attendance/calendar', query: {'month': m});
      final list = res['data'] as List<dynamic>? ?? [];
      final loaded = <String, String>{};
      for (final raw in list) {
        if (raw is! Map) continue;
        final dId = raw['driverId']?.toString();
        final daysMap = raw['days'] as Map?;
        final st = daysMap?[dateStr]?.toString();
        if (dId != null && st != null && st.isNotEmpty) {
          loaded[dId] = st;
        }
      }
      if (mounted) {
        setState(() {
          _statuses
            ..clear()
            ..addAll(loaded);
        });
      }
    } catch (_) {}
  }

  Future<void> _pickDate() async {
    final init = DateTime.tryParse(_selectedDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init.isAfter(DateTime.now()) ? DateTime.now() : init,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      final nextDate = DateFormat('yyyy-MM-dd').format(picked);
      setState(() {
        _selectedDate = nextDate;
        _month = DateFormat('yyyy-MM').format(picked);
      });
      await _loadDateAttendance(nextDate);
    }
  }

  void _setAll(String status) {
    final drivers = context.read<AppDataProvider>().drivers;
    setState(() {
      for (final d in drivers) {
        _statuses[d.id] = status;
      }
    });
  }

  Future<void> _showCalendar(String driverId, String driverName) async {
    String calMonth = _month;
    Map<String, dynamic> days = {};
    Map<String, dynamic> summary = {};
    bool loading = true;
    bool initialized = false;

    Future<void> loadCal(StateSetter setD) async {
      setD(() => loading = true);
      try {
        final res = await ApiClient.get('/drivers/attendance/calendar', query: {'month': calMonth});
        final list = res['data'] as List<dynamic>? ?? [];
        final matches = list
            .map((e) => Map<String, dynamic>.from(e as Map))
            .where((e) => e['driverId']?.toString() == driverId);
        final driverCal = matches.isEmpty ? null : matches.first;
        days = Map<String, dynamic>.from((driverCal?['days'] as Map?) ?? {});
        summary = Map<String, dynamic>.from((driverCal?['summary'] as Map?) ?? {});
      } catch (_) {}
      setD(() => loading = false);
    }

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          if (!initialized) {
            initialized = true;
            Future.microtask(() => loadCal(setD));
          }
          final dt = DateTime.tryParse('$calMonth-01') ?? DateTime.now();
          final daysInMonth = DateTime(dt.year, dt.month + 1, 0).day;
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () {
                    final prev = DateTime(dt.year, dt.month - 1, 1);
                    calMonth = DateFormat('yyyy-MM').format(prev);
                    loadCal(setD);
                  },
                ),
                Expanded(
                  child: Text('$driverName\n$calMonth',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () {
                    final next = DateTime(dt.year, dt.month + 1, 1);
                    calMonth = DateFormat('yyyy-MM').format(next);
                    loadCal(setD);
                  },
                ),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Full: ${summary['full'] ?? 0} • Half: ${summary['half'] ?? 0} • Absent: ${summary['absent'] ?? 0}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  const Text('किसी भी तारीख़ पर टैप कर हाज़िरी लगाएं (हरा=Full, पीला=Half, लाल=Absent)',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  const SizedBox(height: 10),
                  if (loading)
                    const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(daysInMonth, (i) {
                        final dayNum = (i + 1).toString().padLeft(2, '0');
                        final dateStr = '$calMonth-$dayNum';
                        final todayIso = DateFormat('yyyy-MM-dd').format(DateTime.now());
                        final isFuture = dateStr.compareTo(todayIso) > 0;
                        final status = days[dateStr]?.toString();
                        final bg = isFuture
                            ? AppColors.border.withValues(alpha: 0.45)
                            : switch (status) {
                                'full' => AppColors.success,
                                'half' => AppColors.warning,
                                'absent' => AppColors.danger,
                                _ => AppColors.background,
                              };
                        final fg = isFuture
                            ? AppColors.textMuted
                            : (status != null ? Colors.white : AppColors.textSecondary);
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: isFuture
                              ? null
                              : () async {
                            final nextStatus = switch (status) {
                              null => 'full',
                              'full' => 'half',
                              'half' => 'absent',
                              _ => 'full',
                            };
                            days[dateStr] = nextStatus;
                            setD(() {});
                            try {
                              await ApiClient.post('/drivers/attendance/bulk', body: {
                                'date': dateStr,
                                'records': [
                                  {'driverId': driverId, 'status': nextStatus}
                                ],
                              });
                              await loadCal(setD);
                            } catch (_) {}
                          },
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.border),
                            ),
                            alignment: Alignment.center,
                            child: Text(dayNum, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 12)),
                          ),
                        );
                      }),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('बंद करें')),
            ],
          );
        },
      ),
    );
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
        'date': _selectedDate,
        'records': records,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$_selectedDate की हाज़िरी सेव हो गई! ✅'), backgroundColor: AppColors.success),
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
      appBar: AppBar(
        title: Text('हाज़िरी ($_selectedDate)'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.calendar_month, color: AppColors.darkNavy),
            label: const Text('तारीख़ चुनें', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
            onPressed: _pickDate,
          ),
        ],
      ),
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
