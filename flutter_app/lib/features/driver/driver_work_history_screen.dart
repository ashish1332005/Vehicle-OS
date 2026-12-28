import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_config.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/timer_model.dart';
import 'driver_bill_settlement_screen.dart';

/// Driver Own Hisab (3 Clean Sub-Tabs — Strictly Driver's OWN data only!):
/// Tab 1: काम व पेमेंट (Own jobs, who paid Cash/UPI, 1-tap delayed Cash Collection on old Due bills!)
/// Tab 2: मेरे खर्च / डीज़ल (Own uploaded diesel/parts bills with zoomable photo!)
/// Tab 3: कैश जमा (Own cash handovers + clear Cash-in-Hand balance!)
class DriverWorkHistoryScreen extends StatefulWidget {
  const DriverWorkHistoryScreen({super.key});

  @override
  State<DriverWorkHistoryScreen> createState() => _DriverWorkHistoryScreenState();
}

class _DriverWorkHistoryScreenState extends State<DriverWorkHistoryScreen> {
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  bool _loadingSummary = false;
  Map<String, dynamic> _cashSummary = {};
  List<Map<String, dynamic>> _myPurchases = [];
  List<Map<String, dynamic>> _myExpenses = [];
  List<Map<String, dynamic>> _myHandovers = [];

  @override
  void initState() {
    super.initState();
    _loadMySummary();
  }

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() => _month = DateFormat('yyyy-MM').format(next));
    _loadMySummary();
  }

  Future<void> _loadMySummary() async {
    setState(() => _loadingSummary = true);
    try {
      final res = await ApiClient.get('/drivers/my-summary', query: {'month': _month});
      _cashSummary = res['cashSummary'] is Map ? Map<String, dynamic>.from(res['cashSummary'] as Map) : {};
      _myPurchases = (res['purchases'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _myExpenses = (res['expenses'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _myHandovers = (res['handovers'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {}
    if (mounted) setState(() => _loadingSummary = false);
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('dd MMM, hh:mm a').format(ist);
  }

  String _fmt(dynamic v) => NumberFormat.decimalPattern('en_IN').format(((v as num?)?.toDouble() ?? 0).round());

  void _showPhoto(String rawUrl) {
    final url = rawUrl.startsWith('http') ? rawUrl : '${ApiConfig.baseUrl}$rawUrl';
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(14),
        backgroundColor: Colors.black,
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Image.network(url, fit: BoxFit.contain),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final driverId = context.watch<AuthProvider>().user?.driverId;
    final myTimers = data.timers
        .where((t) => driverId == null || t.driverId == driverId)
        .toList();
    final dt = DateTime.parse('$_month-01');
    final cashInHand = ((_cashSummary['cashInHand'] as num?)?.toDouble() ?? 0);

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          // Month Switcher + Cash-in-Hand Strip
          Container(
            color: AppColors.darkNavy,
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => _shiftMonth(-1),
                      icon: const Icon(Icons.chevron_left, color: Colors.white),
                    ),
                    Text(
                      DateFormat('MMMM yyyy').format(dt),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.primary),
                    ),
                    IconButton(
                      onPressed: () => _shiftMonth(1),
                      icon: const Icon(Icons.chevron_right, color: Colors.white),
                    ),
                  ],
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'कैश मिला: ₹${_fmt(_cashSummary['totalCashCollected'])} • जमा: ₹${_fmt(_cashSummary['totalHandedOver'])}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'हाथ में: ₹${_fmt(cashInHand)}',
                        style: TextStyle(
                          color: cashInHand > 0 ? AppColors.primary : AppColors.successLight,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                const TabBar(
                  indicatorColor: AppColors.primary,
                  labelColor: AppColors.primary,
                  unselectedLabelColor: Colors.white70,
                  labelStyle: TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                  tabs: [
                    Tab(text: 'काम व पेमेंट'),
                    Tab(text: 'मेरे खर्च/डीज़ल'),
                    Tab(text: 'कैश जमा'),
                  ],
                ),
              ],
            ),
          ),
          if (_loadingSummary) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: TabBarView(
              children: [
                _buildJobsAndPaymentsTab(myTimers, data),
                _buildMyExpensesTab(),
                _buildMyHandoversTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobsAndPaymentsTab(List<TimerModel> myTimers, AppDataProvider data) {
    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([data.loadTimers(), _loadMySummary()]);
      },
      child: myTimers.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [AppCard(child: Text('अभी कोई काम दर्ज नहीं है।'))],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: myTimers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final t = myTimers[i];
                final custLabel = (t.customerName?.isNotEmpty == true) ? t.customerName! : (t.partyName ?? '-');
                final isPaid = t.paymentStatus == 'paid_cash' || t.paymentStatus == 'paid_online';
                final isDue = t.paymentStatus == 'due' || t.paymentStatus == 'partial';
                final billTag = t.billCode ?? (t.serialNo != null ? '#${t.serialNo}' : '');

                return AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$custLabel${billTag.isNotEmpty ? ' ($billTag)' : ''}',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  '${t.vehicleName} • ${_formatIstTime(t.startTime)}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                Text(
                                  t.billingMode == 'per_trip'
                                      ? 'फेरे: ${t.tripsCount}'
                                      : 'काम: ${t.isActive ? "चालू" : t.formattedDuration}',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                                ),
                                if (t.paidAmount > 0)
                                  Text(
                                    'पेमेंट मिला: ₹${_fmt(t.paidAmount)} (${t.paidMode == 'upi' ? 'ऑनलाइन UPI' : 'नकद'})',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success),
                                  ),
                              ],
                            ),
                          ),
                          if (t.isActive)
                            StatusBadge.success(t.isPaused ? 'ब्रेक' : 'चालू')
                          else if (isPaid)
                            StatusBadge.success(t.paymentStatus == 'paid_online' ? 'UPI ✓' : 'कैश ✓')
                          else if (isDue)
                            StatusBadge.warning('उधार बाकी')
                          else
                            StatusBadge.danger('बिल बाकी'),
                        ],
                      ),
                      if (!t.isActive) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 40),
                            side: BorderSide(color: isDue || t.paymentStatus == 'unpaid' ? AppColors.warning : AppColors.darkNavy),
                          ),
                          icon: Icon(
                            isDue ? Icons.payments_outlined : Icons.receipt_long,
                            size: 18,
                            color: isDue ? AppColors.warning : AppColors.darkNavy,
                          ),
                          label: Text(
                            isDue
                                ? 'आज पैसे मिले (Cash / UPI दर्ज करें)'
                                : (t.paymentStatus == 'unpaid' ? 'बिल व पेमेंट दर्ज करें' : 'बिल देखें / WhatsApp'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DriverBillSettlementScreen(timerId: t.id, initialTimer: t),
                              ),
                            );
                            if (mounted) {
                              await Future.wait([data.loadTimers(), _loadMySummary()]);
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildMyExpensesTab() {
    final allItems = [
      ..._myPurchases.map((p) => {
            'date': p['date'],
            'title': '${p['supplierName'] ?? p['shopName'] ?? '-'} • ${p['itemDescription'] ?? '-'}',
            'subtitle': '${p['vehicleName'] ?? '-'}${p['fuelLitres'] != null ? ' • ${p['fuelLitres']}L' : ''}',
            'amount': p['billedAmount'],
            'isCash': p['isCashPurchase'] == true,
            'photoUrl': p['billPhotoUrl'],
          }),
      ..._myExpenses.map((e) => {
            'date': e['date'],
            'title': '${e['vendorName'] ?? e['categoryKey'] ?? 'खर्च'}',
            'subtitle': '${e['vehicleName'] ?? '-'} • ${e['description'] ?? ''}',
            'amount': e['amount'],
            'isCash': true,
            'photoUrl': null,
          }),
    ];

    return RefreshIndicator(
      onRefresh: _loadMySummary,
      child: allItems.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [AppCard(child: Text('इस महीने आपका कोई डीज़ल या पार्ट्स खर्च दर्ज नहीं है।'))],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: allItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final it = allItems[i];
                final photo = it['photoUrl']?.toString();
                final amt = (it['amount'] as num?)?.toDouble();
                return AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it['title']?.toString() ?? '-',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                            Text('${it['date'] ?? '-'} • ${it['subtitle'] ?? ''}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            Text(
                              it['isCash'] == true ? '💵 नकद दिया' : '📒 पंप / दुकान खाते में (उधार)',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      if (amt != null && amt > 0)
                        Text('₹${_fmt(amt)}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy))
                      else
                        StatusBadge.warning('बाकी बिल'),
                      if (photo != null && photo.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.photo_camera_back, color: AppColors.darkNavy),
                          onPressed: () => _showPhoto(photo),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildMyHandoversTab() {
    return RefreshIndicator(
      onRefresh: _loadMySummary,
      child: _myHandovers.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [AppCard(child: Text('इस महीने कोई कैश जमा (Handover) दर्ज नहीं है।'))],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _myHandovers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final h = _myHandovers[i];
                return AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user, color: AppColors.success, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${h['receiverName'] ?? 'मालिक'} को जमा',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                            Text('${h['date'] ?? '-'} • ${h['paymentMode'] ?? 'cash'}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      Text(
                        '₹${_fmt(h['amount'])}',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.success),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
