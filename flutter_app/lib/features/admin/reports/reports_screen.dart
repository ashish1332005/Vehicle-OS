import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/providers/app_data_provider.dart';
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
  List<dynamic> _discounts = [];
  double _totalDiscount = 0;
  String? _vehicleId;
  String? _driverId;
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
      final q = <String, String>{
        'from': _fromCtrl.text.trim(),
        'to': _toCtrl.text.trim(),
        if (_vehicleId != null) 'vehicleId': _vehicleId!,
        if (_driverId != null) 'driverId': _driverId!,
      };
      final res = await ApiClient.get('/reports/profit-loss', query: q);
      _pl = res['data'] as Map<String, dynamic>?;
      final discRes = await ApiClient.get('/timers/discounts', query: q);
      _discounts = discRes['data'] as List<dynamic>? ?? [];
      _totalDiscount = (discRes['totalDiscount'] as num?)?.toDouble() ?? 0;
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _downloadPdf(String reportPath) async {
    final token = await StorageService.getToken() ?? '';
    final url =
        '${ApiConfig.apiRoot}$reportPath?from=${_fromCtrl.text.trim()}&to=${_toCtrl.text.trim()}&format=pdf&token=$token';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _downloadCsv() async {
    final token = await StorageService.getToken() ?? '';
    final url =
        '${ApiConfig.apiRoot}/reports/export-csv?from=${_fromCtrl.text.trim()}&to=${_toCtrl.text.trim()}&token=$token';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  String _photoUrl(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    return '${ApiConfig.baseUrl}$raw';
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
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
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      value: _vehicleId,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'गाड़ी (Optional)'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('सभी गाड़ियाँ')),
                        ...data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))),
                      ],
                      onChanged: (v) {
                        setState(() => _vehicleId = v);
                        _loadProfitLoss();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      value: _driverId,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'ड्राइवर (Optional)'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('सभी ड्राइवर')),
                        ...data.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))),
                      ],
                      onChanged: (v) {
                        setState(() => _driverId = v);
                        _loadProfitLoss();
                      },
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
                if (((summary['totalDiscount'] as num?) ?? 0) > 0)
                  _Row('कुल छूट दी (Discount)', '₹${summary['totalDiscount']}', AppColors.warning),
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
        const Text('PDF / Excel डाउनलोड करें', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.success,
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 52),
          ),
          icon: const Icon(Icons.table_chart),
          label: const Text('Excel / CSV डाउनलोड (Tally / CA के लिए)'),
          onPressed: _downloadCsv,
        ),
        const SizedBox(height: 8),
        _PdfButton('किराया रिपोर्ट PDF (Rent Report)', () => _downloadPdf('/reports/rent')),
        const SizedBox(height: 8),
        _PdfButton('खर्च रिपोर्ट PDF (Expense Report)', () => _downloadPdf('/reports/expenses')),
        const SizedBox(height: 8),
        _PdfButton('सर्विस इतिहास PDF (Service History)', () => _downloadPdf('/reports/service-history')),
        const SizedBox(height: 8),
        _PdfButton('प्रॉफ़िट-लॉस PDF (Net P&L)', () => _downloadPdf('/reports/profit-loss')),
        if (_discounts.isNotEmpty) ...[
          const SizedBox(height: 20),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text('छूट / कम रेट रिपोर्ट (Customer Discount)',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    Text('कुल: ₹${_totalDiscount.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.danger)),
                  ],
                ),
                const Divider(height: 16),
                ..._discounts.map((raw) {
                  final t = Map<String, dynamic>.from(raw as Map);
                  final party = t['partyId'] as Map?;
                  final drv = t['driverId'] as Map?;
                  final veh = t['vehicleId'] as Map?;
                  final custName = (t['customerName']?.toString().isNotEmpty == true)
                      ? t['customerName'].toString()
                      : (party?['name']?.toString() ?? '-');
                  final custMob = (t['customerMobile']?.toString().isNotEmpty == true)
                      ? t['customerMobile'].toString()
                      : (party?['mobile']?.toString() ?? '');
                  final photo = _photoUrl(t['customerPhotoUrl']?.toString());
                  final discAmt = (t['discountAmount'] as num?)?.toDouble() ?? 0;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (photo.isNotEmpty) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(photo, width: 46, height: 46, fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$custName ${custMob.isNotEmpty ? "• $custMob" : ""}',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                              Text('ड्राइवर: ${drv?['name'] ?? '-'} • ${veh?['name'] ?? '-'}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                              Text('रेट: ₹${t['maxRate'] ?? '-'} → ₹${t['agreedRate'] ?? t['rate'] ?? '-'}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.danger, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        Text('₹${discAmt.toStringAsFixed(0)}',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppColors.danger)),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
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
