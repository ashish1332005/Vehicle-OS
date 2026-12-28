import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';

/// Unified Cash vs Online (UPI/Bank) Diary — Zero Double Entry!
/// Automatically separates every Party Payment, Driver Cash Handover, Expense,
/// and Driver Upad into Cash (Galla) vs Online (UPI/Bank) with live balances.
class CashbookDiaryScreen extends StatefulWidget {
  const CashbookDiaryScreen({super.key});

  @override
  State<CashbookDiaryScreen> createState() => _CashbookDiaryScreenState();
}

class _CashbookDiaryScreenState extends State<CashbookDiaryScreen> {
  String _period = 'month'; // today, month, custom
  String _mode = 'all'; // all, cash, online
  String _from = DateFormat('yyyy-MM-01').format(DateTime.now());
  String _to = DateFormat('yyyy-MM-dd').format(DateTime.now());
  String _query = '';
  final _searchCtrl = TextEditingController();
  Map<String, dynamic> _summary = {};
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
      await ApiClient.put('/settings', body: {
        'opening_cash_balance': cashCtrl.text.trim().isEmpty ? '0' : cashCtrl.text.trim(),
        'opening_online_balance': onlineCtrl.text.trim().isEmpty ? '0' : onlineCtrl.text.trim(),
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ओपनिंग बैलेंस अपडेट हो गया!'), backgroundColor: AppColors.success),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            // Period & Opening Balance bar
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
            const SizedBox(height: 10),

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
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('आया: +₹${_fmt(_summary['cashIn'])}',
                            style: const TextStyle(fontSize: 11, color: AppColors.success, fontWeight: FontWeight.w700)),
                        Text('गया: -₹${_fmt(_summary['cashOut'])}',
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
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('आया: +₹${_fmt(_summary['onlineIn'])}',
                            style: const TextStyle(fontSize: 11, color: AppColors.success, fontWeight: FontWeight.w700)),
                        Text('गया: -₹${_fmt(_summary['onlineOut'])}',
                            style: const TextStyle(fontSize: 11, color: Colors.redAccent, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Mode Tabs: All / Cash / Online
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
            const SizedBox(height: 10),

            // Search box
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                hintText: 'पार्टी, ड्राइवर, गाड़ी या नोट से खोजें...',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),

            if (_loading)
              const LoadingView()
            else if (visible.isEmpty)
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
                          width: 40,
                          height: 40,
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
                              Text(
                                e['title']?.toString() ?? '-',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                              ),
                              Text(
                                '${e['date']} • ${e['sourceLabel'] ?? ''}',
                                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                              ),
                              if ((e['subtitle']?.toString() ?? '').isNotEmpty)
                                Text(
                                  e['subtitle'].toString(),
                                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${isIn ? '+' : '-'}₹${_fmt(e['amount'])}',
                              style: TextStyle(
                                fontSize: 16,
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
        ),
      ),
    );
  }
}
