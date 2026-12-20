import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';

class SalaryScreen extends StatefulWidget {
  const SalaryScreen({super.key});

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> {
  List<dynamic> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/drivers/salary-summary');
      _rows = res['data'] as List<dynamic>? ?? [];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _showUpadHistory(String driverId, String name) async {
    try {
      final res = await ApiClient.get('/drivers/$driverId/advances');
      final advances = res['advances'] as List<dynamic>? ?? [];
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('$name — उपाड़ इतिहास'),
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
                              Text('${a['paymentMode']?.toString().toUpperCase() ?? 'CASH'}${a['notes'] != null ? ' • ${a['notes']}' : ''}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$name — उपाड़ (Advance)'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'उपाड़ राशि (₹)'),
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
      });
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('सैलरी एवं उपाड़ लेज़र')),
      body: _loading
          ? const LoadingView()
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final r = Map<String, dynamic>.from(_rows[i] as Map);
                final driverId = r['driverId']?.toString() ?? '';
                final driverName = r['driverName']?.toString() ?? '-';
                final net = (r['netPayable'] as num?)?.toDouble() ?? 0;
                return AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(driverName,
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                            icon: const Icon(Icons.history, size: 16),
                            label: const Text('History', style: TextStyle(fontSize: 12)),
                            onPressed: () => _showUpadHistory(driverId, driverName),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.warning,
                              minimumSize: const Size(0, 36),
                            ),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('उपाड़', style: TextStyle(fontSize: 12)),
                            onPressed: () => _addAdvance(driverId, driverName),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text('कमाई: ₹${r['grossEarned']}  |  उपाड़: ₹${r['totalAdvance']}',
                          style: const TextStyle(color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Text(
                        'बकाया सैलरी: ₹${net.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: net >= 0 ? AppColors.success : AppColors.danger,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
