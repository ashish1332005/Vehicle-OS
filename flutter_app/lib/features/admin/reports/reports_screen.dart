import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _fromCtrl = TextEditingController(
    text: DateFormat('yyyy-MM-01').format(DateTime.now()),
  );
  final _toCtrl = TextEditingController(
    text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
  );
  Map<String, dynamic>? _pl;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadProfitLoss();
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfitLoss() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/reports/profit-loss', query: {
        'from': _fromCtrl.text.trim(),
        'to': _toCtrl.text.trim(),
      });
      _pl = res['data'] as Map<String, dynamic>?;
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _downloadPdf(String reportPath) async {
    final token = await StorageService.getToken() ?? '';
    final url =
        '${ApiConfig.apiRoot}$reportPath?from=${_fromCtrl.text.trim()}&to=${_toCtrl.text.trim()}&format=pdf&token=$token';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final summary = _pl?['summary'] as Map<String, dynamic>? ?? {};
    final netProfit = (summary['netProfit'] as num?)?.toDouble() ?? 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Date-to-Date रिपोर्ट फ़िल्टर',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _fromCtrl,
                      decoration: const InputDecoration(labelText: 'शुरुआत (From)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _toCtrl,
                      decoration: const InputDecoration(labelText: 'अंत (To)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                icon: const Icon(Icons.analytics_outlined),
                label: const Text('रिपोर्ट निकालें'),
                onPressed: _loadProfitLoss,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const LoadingView()
        else if (_pl != null) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('नेट प्रॉफ़िट व लॉस (Profit & Loss)',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const Divider(height: 20),
                _Row('कुल कमाई (Rent Income)', '₹${summary['totalRentIncome'] ?? 0}', AppColors.success),
                _Row('कुल खर्च (Expenses)', '₹${summary['totalExpenses'] ?? 0}', AppColors.danger),
                _Row('ड्राइवर सैलरी', '₹${summary['totalDriverSalary'] ?? 0}', AppColors.warning),
                const Divider(height: 16),
                _Row(
                  'शुद्ध मुनाफ़ा (Net Profit)',
                  '₹${netProfit.toStringAsFixed(0)}',
                  netProfit >= 0 ? AppColors.success : AppColors.danger,
                  bold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if ((_pl!['vehicleBreakdown'] as List<dynamic>? ?? []).isNotEmpty) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('गाड़ी-वार मुनाफ़ा (Vehicle-wise P&L)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const Divider(height: 16),
                  ...(_pl!['vehicleBreakdown'] as List<dynamic>).map((raw) {
                    final v = Map<String, dynamic>.from(raw as Map);
                    final p = (v['netProfit'] as num?)?.toDouble() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${v['vehicleName']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text('आय: ₹${v['rentIncome']} • खर्च: ₹${v['expenses']}',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          Text(
                            '₹${p.toStringAsFixed(0)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: p >= 0 ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if ((_pl!['categoryBreakdown'] as List<dynamic>? ?? []).isNotEmpty) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('खर्च कैटेगरी विवरण (Category Breakdown)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const Divider(height: 16),
                  ...(_pl!['categoryBreakdown'] as List<dynamic>).map((raw) {
                    final c = Map<String, dynamic>.from(raw as Map);
                    return _Row('${c['categoryKey']} (${c['count']})', '₹${c['totalAmount']}', AppColors.danger);
                  }),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ],
        const Text('PDF डाउनलोड करें', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        _PdfButton('किराया रिपोर्ट PDF (Rent Report)', () => _downloadPdf('/reports/rent')),
        const SizedBox(height: 8),
        _PdfButton('खर्च रिपोर्ट PDF (Expense Report)', () => _downloadPdf('/reports/expenses')),
        const SizedBox(height: 8),
        _PdfButton('सर्विस इतिहास PDF (Service History)', () => _downloadPdf('/reports/service-history')),
        const SizedBox(height: 8),
        _PdfButton('प्रॉफ़िट-लॉस PDF (Net P&L)', () => _downloadPdf('/reports/profit-loss')),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool bold;
  const _Row(this.label, this.value, this.color, {this.bold = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500, fontSize: bold ? 16 : 14)),
          Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: bold ? 20 : 15)),
        ],
      ),
    );
  }
}

class _PdfButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _PdfButton(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 52),
        alignment: Alignment.centerLeft,
      ),
      icon: const Icon(Icons.picture_as_pdf, color: AppColors.danger),
      label: Text(label),
      onPressed: onTap,
    );
  }
}
