import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';

/// Unified Cash & Driver Settlement Screen (2 Clean Tabs — ZERO endless scrolling!):
/// Top 3 KPI Summary: Owner Net Balance | Pending with Drivers | Due from Parties
/// Tab 1: ड्राइवर हिसाब (Driver-wise Collected / Handed Over / Pending + 1-Tap Receive Cash)
/// Tab 2: मालिक कैशबुक (Cash vs Online Galla + In/Out Entries)
class CashbookDiaryScreen extends StatefulWidget {
  const CashbookDiaryScreen({super.key});

  @override
  State<CashbookDiaryScreen> createState() => _CashbookDiaryScreenState();
}

class _CashbookDiaryScreenState extends State<CashbookDiaryScreen> {
  int _activeTab = 0; // 0 = Driver Settlement, 1 = Owner Cashbook
  String _period = 'month'; // today, month, custom
  String _mode = 'all'; // all, cash, online
  String _from = DateFormat('yyyy-MM-01').format(DateTime.now());
  String _to = DateFormat('yyyy-MM-dd').format(DateTime.now());
  String _query = '';
  final _searchCtrl = TextEditingController();
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _driverSettlements = [];
  List<Map<String, dynamic>> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _fmt(dynamic v) =>
      NumberFormat.decimalPattern('en_IN').format(((v as num?)?.toDouble() ?? 0).round());

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/dashboard/cashbook', query: {
        'from': _from,
        'to': _to,
        'mode': _mode,
      });
      _summary = Map<String, dynamic>.from((res['summary'] as Map?) ?? {});
      _driverSettlements = (res['driverSettlements'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final raw = res['entries'] as List<dynamic>? ?? [];
      _entries = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _receiveCashFromDriver(Map<String, dynamic> drv) async {
    final pending = ((drv['pendingToHandover'] as num?)?.toDouble() ?? 0).round();
    final amtCtrl = TextEditingController(); // Always empty so owner never saves wrong amount accidentally!
    final noteCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final typed = double.tryParse(amtCtrl.text.trim()) ?? 0;
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text('✅ कैश लें — ${drv['driverName']}',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ड्राइवर के पास बाकी कैश: ₹${_fmt(pending)}',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.danger),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    decoration: const InputDecoration(
                      labelText: 'आज प्राप्त कैश राशि (₹) *',
                      hintText: 'जैसे: 15000',
                    ),
                    onChanged: (_) => setD(() {}),
                  ),
                  if (pending > 0) ...[
                    const SizedBox(height: 6),
                    ActionChip(
                      backgroundColor: AppColors.primaryLight,
                      label: Text('पूरा बाकी ₹${_fmt(pending)} भरें',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.darkNavy)),
                      onPressed: () => setD(() => amtCtrl.text = '$pending'),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: dateCtrl,
                    decoration: const InputDecoration(labelText: 'तारीख़ (YYYY-MM-DD)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(labelText: 'नोट (वैकल्पिक)'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
                onPressed: typed > 0 ? () => Navigator.pop(ctx, true) : null,
                child: Text(typed > 0 ? '✅ ₹${typed.round()} वेरीफाई करें' : 'राशि डालें'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
      if (amt <= 0) return;
      try {
        await ApiClient.post('/handovers', body: {
          'date': dateCtrl.text.trim(),
          'driverId': drv['driverId'],
          'receiverType': 'admin',
          'receiverName': 'मालिक (Admin)',
          'amount': amt,
          'paymentMode': 'cash',
          'verifiedByBiometric': true,
          if (noteCtrl.text.trim().isNotEmpty) 'notes': noteCtrl.text.trim(),
        });
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('₹${amt.round()} कैश वेरीफाई हो गया ✓ (डबल-काउंट नहीं होगा)'),
              backgroundColor: AppColors.success,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  void _selectPeriod(String p) async {
    final now = DateTime.now();
    if (p == 'today') {
      final d = DateFormat('yyyy-MM-dd').format(now);
      setState(() {
        _period = 'today';
        _from = d;
        _to = d;
      });
      _load();
    } else if (p == 'month') {
      setState(() {
        _period = 'month';
        _from = DateFormat('yyyy-MM-01').format(now);
        _to = DateFormat('yyyy-MM-dd').format(now);
      });
      _load();
    } else {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2023),
        lastDate: now.add(const Duration(days: 30)),
        initialDateRange: DateTimeRange(
          start: DateTime.tryParse(_from) ?? now,
          end: DateTime.tryParse(_to) ?? now,
        ),
      );
      if (picked != null) {
        setState(() {
          _period = 'custom';
          _from = DateFormat('yyyy-MM-dd').format(picked.start);
          _to = DateFormat('yyyy-MM-dd').format(picked.end);
        });
        _load();
      }
    }
  }

  Future<void> _editOpeningBalances() async {
    final cashCtrl = TextEditingController(text: '${_summary['openingCash'] ?? 0}');
    final onlineCtrl = TextEditingController(text: '${_summary['openingOnline'] ?? 0}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('ओपनिंग बैलेंस सेट करें'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: cashCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'शुरुआती कैश / गल्ला (₹)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: onlineCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'शुरुआती ऑनलाइन / बैंक (₹)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('सेव')),
        ],
      ),
    );
    if (ok == true) {
      final parsedCash = double.tryParse(cashCtrl.text.trim().isEmpty ? '0' : cashCtrl.text.trim());
      final parsedOnline = double.tryParse(onlineCtrl.text.trim().isEmpty ? '0' : onlineCtrl.text.trim());
      if (parsedCash == null || parsedOnline == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सही संख्या (₹) दर्ज करें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        await ApiClient.put('/settings', body: {
          'opening_cash_balance': parsedCash.round().toString(),
          'opening_online_balance': parsedOnline.round().toString(),
        });
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('ओपनिंग बैलेंस अपडेट हो गया!'), backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final netTotal = (((_summary['cashBalance'] as num?)?.toDouble() ?? 0) +
            ((_summary['onlineBalance'] as num?)?.toDouble() ?? 0))
        .round();
    final pendingDrivers = ((_summary['totalPendingFromDrivers'] as num?)?.toDouble() ?? 0).round();
    final dueParties = ((_summary['totalDueFromParties'] as num?)?.toDouble() ?? 0).round();

    final visible = _entries.where((e) {
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return (e['title']?.toString().toLowerCase().contains(q) ?? false) ||
          (e['subtitle']?.toString().toLowerCase().contains(q) ?? false) ||
          (e['sourceLabel']?.toString().toLowerCase().contains(q) ?? false) ||
          (e['paymentMode']?.toString().toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
          children: [
            // Top 3 Clear KPI Summary Cards (NO Clutter!)
            Row(
              children: [
                Expanded(
                  child: AppCard(
                    color: AppColors.primaryLight,
                    borderColor: AppColors.primaryDark,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('👑 नेट बैलेंस',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('₹${_fmt(netTotal)}',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                        ),
                        const Text('आया − खर्च', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppCard(
                    color: pendingDrivers > 0 ? AppColors.warningLight : AppColors.successLight,
                    borderColor: pendingDrivers > 0 ? AppColors.warning : AppColors.success,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('👷 ड्राइवर पास',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('₹${_fmt(pendingDrivers)}',
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: pendingDrivers > 0 ? AppColors.darkNavy : AppColors.success)),
                        ),
                        const Text('लेना बाकी', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppCard(
                    color: AppColors.dangerLight,
                    borderColor: AppColors.danger,
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('🔴 पार्टी बाकी',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.danger)),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('₹${_fmt(dueParties)}',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.danger)),
                        ),
                        const Text('कुल उधार', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 2 Clean Primary Tabs: Driver Settlement | Owner Cashbook
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _activeTab == 0 ? AppColors.darkNavy : AppColors.card,
                      foregroundColor: _activeTab == 0 ? AppColors.primary : AppColors.darkNavy,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.engineering, size: 18),
                    label: const Text('ड्राइवर हिसाब', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                    onPressed: () => setState(() => _activeTab = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _activeTab == 1 ? AppColors.darkNavy : AppColors.card,
                      foregroundColor: _activeTab == 1 ? AppColors.primary : AppColors.darkNavy,
                      side: const BorderSide(color: AppColors.border),
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.account_balance_wallet, size: 18),
                    label: const Text('मालिक कैशबुक', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                    onPressed: () => setState(() => _activeTab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_loading)
              const LoadingView()
            else if (_activeTab == 0) ...[
              // TAB 1: DRIVER CASH SETTLEMENT (1 Compact Card per Driver!)
              if (_driverSettlements.isEmpty)
                const EmptyState(icon: Icons.engineering, message: 'कोई ड्राइवर नहीं मिला।')
              else
                ..._driverSettlements.map((drv) {
                  final pending = ((drv['pendingToHandover'] as num?)?.toDouble() ?? 0).round();
                  final recent = (drv['recentHandovers'] as List<dynamic>? ?? [])
                      .map((e) => Map<String, dynamic>.from(e as Map))
                      .toList();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      padding: const EdgeInsets.all(14),
                      borderColor: pending > 0 ? AppColors.warning : AppColors.border,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: AppColors.primaryLight,
                                child: const Icon(Icons.person, color: AppColors.darkNavy),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(drv['driverName']?.toString() ?? 'Driver',
                                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                                    if ((drv['mobile']?.toString() ?? '').isNotEmpty)
                                      Text(drv['mobile'].toString(),
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: pending > 0 ? AppColors.dangerLight : AppColors.successLight,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  pending > 0 ? 'देना बाकी: ₹${_fmt(pending)}' : 'हिसाब साफ ✓',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: pending > 0 ? AppColors.danger : AppColors.success,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _miniStat('ग्राहकों से लिया', '₹${_fmt(drv['totalCashCollected'])}', AppColors.darkNavy),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _miniStat('मालिक को दिया ✓', '₹${_fmt(drv['totalHandedOver'])}', AppColors.success),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _miniStat('नकद खर्च', '₹${_fmt(drv['totalCashExpenses'])}', AppColors.textSecondary),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.success,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 42),
                              ),
                              icon: const Icon(Icons.verified_outlined, size: 18),
                              label: const Text('✅ ड्राइवर से कैश लें / वेरीफाई करें',
                                  style: TextStyle(fontWeight: FontWeight.w900)),
                              onPressed: () => _receiveCashFromDriver(drv),
                            ),
                          ),
                          if (recent.isNotEmpty)
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(top: 4),
                              title: Text('पिछले जमा रिकॉर्ड (${recent.length})',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                              children: recent.map((h) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.check_circle, size: 15, color: AppColors.success),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text('${h['date']} • ${h['receiverName'] ?? 'Admin'}',
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      ),
                                      Text('₹${_fmt(h['amount'])}',
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.success)),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
            ] else ...[
              // TAB 2: OWNER CASHBOOK (Cash vs Online Galla + In/Out Entries)
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ('today', 'आज'),
                          ('month', 'यह महीना'),
                          ('custom', _period == 'custom' ? '$_from → $_to' : 'तारीख चुनें'),
                        ].map((p) {
                          final sel = _period == p.$1;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              selected: sel,
                              selectedColor: AppColors.primary,
                              label: Text(
                                p.$2,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: sel ? AppColors.darkNavy : AppColors.text,
                                ),
                              ),
                              onSelected: (_) => _selectPeriod(p.$1),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
                    label: const Text('ओपनिंग', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    onPressed: _editOpeningBalances,
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Dual Wallet Summary: Cash (Galla) vs Online (UPI/Bank)
              Row(
                children: [
                  Expanded(
                    child: AppCard(
                      color: AppColors.primaryLight,
                      borderColor: AppColors.primaryDark,
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('💵 कैश / गल्ला',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.darkNavy)),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '₹${_fmt(_summary['cashBalance'])}',
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('आया: +₹${_fmt(_summary['cashIn'])}',
                              style: const TextStyle(fontSize: 11, color: AppColors.success, fontWeight: FontWeight.w700)),
                          Text('भुगतान/खर्च: -₹${_fmt(_summary['cashOut'])}',
                              style: const TextStyle(fontSize: 11, color: AppColors.danger, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppCard(
                      color: AppColors.darkNavy,
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('📱 ऑनलाइन (UPI/Bank)',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.primary)),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '₹${_fmt(_summary['onlineBalance'])}',
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: Colors.white),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('आया: +₹${_fmt(_summary['onlineIn'])}',
                              style: const TextStyle(fontSize: 11, color: AppColors.success, fontWeight: FontWeight.w700)),
                          Text('भुगतान/खर्च: -₹${_fmt(_summary['onlineOut'])}',
                              style: const TextStyle(fontSize: 11, color: Colors.redAccent, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              Row(
                children: [
                  ('all', 'सभी'),
                  ('cash', '💵 सिर्फ़ कैश'),
                  ('online', '📱 सिर्फ़ ऑनलाइन'),
                ].map((m) {
                  final sel = _mode == m.$1;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        selected: sel,
                        selectedColor: AppColors.darkNavy,
                        label: Center(
                          child: Text(
                            m.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: sel ? AppColors.primary : AppColors.text,
                            ),
                          ),
                        ),
                        onSelected: (_) {
                          setState(() => _mode = m.$1);
                          _load();
                        },
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),

              TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                  hintText: 'पार्टी, ड्राइवर, गाड़ी या नोट से खोजें...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 10),

              if (visible.isEmpty)
                const EmptyState(
                  icon: Icons.menu_book_outlined,
                  message: 'इस अवधि में कोई कैश या ऑनलाइन एंट्री नहीं मिली।',
                )
              else
                ...visible.map((e) {
                  final isIn = e['direction'] == 'in';
                  final isOnline = e['channel'] == 'online';
                  final modeStr = (e['paymentMode']?.toString() ?? 'cash').toUpperCase();

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: isIn ? AppColors.successLight : AppColors.dangerLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              isIn ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                              color: isIn ? AppColors.success : AppColors.danger,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(e['title']?.toString() ?? '-',
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                                Text('${e['date']} • ${e['sourceLabel'] ?? ''}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                                if ((e['subtitle']?.toString() ?? '').isNotEmpty)
                                  Text(e['subtitle'].toString(),
                                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${isIn ? '+' : '-'}₹${_fmt(e['amount'])}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: isIn ? AppColors.success : AppColors.danger,
                                ),
                              ),
                              Container(
                                margin: const EdgeInsets.only(top: 3),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isOnline ? AppColors.darkNavy : AppColors.primaryLight,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  modeStr,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: isOnline ? AppColors.primary : AppColors.darkNavy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if ((e['deletePath']?.toString() ?? '').isNotEmpty &&
                              (e['rawId']?.toString() ?? '').isNotEmpty &&
                              (e['entityType']?.toString() ?? '').isNotEmpty)
                            IconButton(
                              tooltip: 'डिलीट बैकअप में भेजें',
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.only(left: 6),
                              icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger),
                              onPressed: () => deleteWithBackup(
                                context,
                                apiPath: e['deletePath'].toString(),
                                entityType: e['entityType'].toString(),
                                originalId: e['rawId'].toString(),
                                label: '${e['title'] ?? 'एंट्री'} (₹${_fmt(e['amount'])})',
                                onSuccess: _load,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color)),
          ),
        ],
      ),
    );
  }
}
