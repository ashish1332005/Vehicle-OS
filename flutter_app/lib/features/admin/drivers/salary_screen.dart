import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import 'driver_detail_screen.dart';

/// Complete Monthly & Daily Driver Hisab (Salary + Upad + Cash-in-Hand Reconciliation).
class SalaryScreen extends StatefulWidget {
  const SalaryScreen({super.key});

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> {
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  List<dynamic> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() => _month = DateFormat('yyyy-MM').format(next));
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/drivers/salary-summary', query: {'month': _month});
      _rows = res['data'] as List<dynamic>? ?? [];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _showUpadHistory(String driverId, String name) async {
    try {
      final res = await ApiClient.get('/drivers/$driverId/advances', query: {'month': _month});
      final advances = res['advances'] as List<dynamic>? ?? [];
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('$name — उपाड़ इतिहास ($_month)'),
          content: SizedBox(
            width: 340,
            child: advances.isEmpty
                ? const Text('इस महीने कोई उपाड़ दर्ज नहीं है।')
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: advances.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (_, i) {
                      final a = Map<String, dynamic>.from(advances[i] as Map);
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a['date']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(
                                '${a['paymentMode']?.toString().toUpperCase() ?? 'CASH'}${a['notes'] != null ? ' • ${a['notes']}' : ''}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                          Text('₹${a['amount']}',
                              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.danger)),
                        ],
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('बंद करें')),
          ],
        ),
      );
    } catch (_) {}
  }

  Future<void> _addAdvance(String driverId, String name) async {
    final ctrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('$name — उपाड़ (Advance)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'उपाड़ राशि (₹) *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(labelText: 'नोट (वैकल्पिक)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('सेव'),
          ),
        ],
      ),
    );
    if (ok == true && (double.tryParse(ctrl.text) ?? 0) > 0) {
      await ApiClient.post('/drivers/$driverId/advances', body: {
        'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'amount': double.parse(ctrl.text),
        'paymentMode': 'cash',
        if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
      });
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.parse('$_month-01');

    return Scaffold(
      appBar: AppBar(title: const Text('ड्राइवर सैलरी व कैश हिसाब')),
      body: Column(
        children: [
          // Month selector bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
          ),
          Expanded(
            child: _loading
                ? const LoadingView()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _rows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (ctx, i) {
                        final r = Map<String, dynamic>.from(_rows[i] as Map);
                        final driverId = r['driverId']?.toString() ?? '';
                        final driverName = r['driverName']?.toString() ?? '-';
                        final net = (r['netPayable'] as num?)?.toDouble() ?? 0;
                        final cashBal = (r['cashBalance'] as num?)?.toDouble() ?? 0;

                        return AppCard(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DriverDetailScreen(
                                driverId: driverId,
                                driverName: driverName,
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(driverName,
                                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                  ),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                                    icon: const Icon(Icons.history, size: 16),
                                    label: const Text('उपाड़', style: TextStyle(fontSize: 12)),
                                    onPressed: () => _showUpadHistory(driverId, driverName),
                                  ),
                                  const SizedBox(width: 6),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: AppColors.darkNavy,
                                      minimumSize: const Size(0, 36),
                                    ),
                                    icon: const Icon(Icons.add, size: 16),
                                    label: const Text('उपाड़ दें', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                    onPressed: () => _addAdvance(driverId, driverName),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'हाज़िरी: Full ${r['fullDays']} • Half ${r['halfDays']} • Absent ${r['absentDays']}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                              const Divider(height: 16),
                              // Block 1: Salary & Upad
                              const Text('1. सैलरी व उपाड़ हिसाब', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('सैलरी: ₹${r['grossEarned']}'),
                                  Text('उपाड़: ₹${r['totalAdvance']}', style: const TextStyle(color: AppColors.danger)),
                                  Text(
                                    'बाकी: ₹${net.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: net >= 0 ? AppColors.success : AppColors.danger,
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 16),
                              // Block 2: Monthly Cash Collection & Handover Hisab
                              const Text('2. महीने का काम, खर्च व कैश जमा', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('काम: ₹${r['monthIncome'] ?? 0}', style: const TextStyle(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w700)),
                                  Text('खर्च: ₹${r['monthExpenses'] ?? 0}', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                                  Text('जमा: ₹${r['monthCashDeposited'] ?? 0}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'ड्राइवर कैश बैलेंस (काम − खर्च − जमा): ₹${cashBal.toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: cashBal > 0 ? AppColors.warning : AppColors.success,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
