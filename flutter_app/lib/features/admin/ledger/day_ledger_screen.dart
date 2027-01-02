import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/biometric_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../drivers/driver_detail_screen.dart';

/// Clean KhataBook Calendar Screen (Admin):
/// Level 1: Pick any date -> see Daily P&L Summary + Clean Driver Cards (NOT a long messy list).
/// Tap any Driver Card -> Driver Header + Customers -> Tap Customer -> Yellow JCB-2011 Bill PDF!
/// Also manages Family Members (with 4-digit Secret PIN) & real Biometric Cash Receive.
class DayLedgerScreen extends StatefulWidget {
  const DayLedgerScreen({super.key});

  @override
  State<DayLedgerScreen> createState() => _DayLedgerScreenState();
}

class _DayLedgerScreenState extends State<DayLedgerScreen> {
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  String _selectedDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
  Map<String, dynamic>? _ledger;
  List<dynamic> _family = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/dashboard/day-ledger', query: {'date': _selectedDate});
      _ledger = res;
      final famRes = await ApiClient.get('/handovers/family');
      _family = famRes['data'] as List<dynamic>? ?? [];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() {
      _month = DateFormat('yyyy-MM').format(next);
      _selectedDate = '$_month-01';
    });
    _load();
  }

  String _fmtMinutes(num? mins) {
    final m = (mins ?? 0).round();
    if (m <= 0) return '0 मि';
    final h = m ~/ 60;
    final rem = m % 60;
    if (h == 0) return '$rem मि';
    if (rem == 0) return '$h घं';
    return '$h घं $rem मि';
  }

  Future<void> _addFamilyMember() async {
    final nameCtrl = TextEditingController();
    final relCtrl = TextEditingController(text: 'Family');
    final mobCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('परिवार सदस्य जोड़ें (कैश वेरिफाई हेतु)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'नाम *')),
              const SizedBox(height: 10),
              TextField(controller: relCtrl, decoration: const InputDecoration(labelText: 'रिश्ता (भाई, पिता, पत्नी)')),
              const SizedBox(height: 10),
              TextField(controller: mobCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'मोबाइल नंबर')),
              const SizedBox(height: 10),
              TextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: '4-अंकों का गुप्त PIN *',
                  helperText: 'ड्राइवर के फोन पर कैश वेरिफाई करने हेतु',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('जोड़ें'),
          ),
        ],
      ),
    );
    if (ok == true) {
      if (nameCtrl.text.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सदस्य का नाम लिखें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        await ApiClient.post('/handovers/family', body: {
          'name': nameCtrl.text.trim(),
          'relation': relCtrl.text.trim(),
          if (mobCtrl.text.trim().isNotEmpty) 'mobile': mobCtrl.text.trim(),
          if (pinCtrl.text.trim().isNotEmpty) 'secretPin': pinCtrl.text.trim(),
          'fingerprintEnabled': true,
        });
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('परिवार सदस्य जुड़ गया!'), backgroundColor: AppColors.success),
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

  Future<void> _recordCashReceive() async {
    final drivers = context.read<AppDataProvider>().drivers;
    if (drivers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('पहले ड्राइवर जोड़ें।'), backgroundColor: AppColors.warning),
      );
      return;
    }

    String selectedDriverId = drivers.first.id;
    String receiverId = 'admin';
    String receiverType = 'admin';
    String receiverName = 'Admin / मालिक';
    final amountCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('कैश लिया (फिंगरप्रिंट वेरिफाई)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: selectedDriverId,
                  decoration: const InputDecoration(labelText: 'किस ड्राइवर से लिया?'),
                  items: drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))).toList(),
                  onChanged: (v) => setD(() => selectedDriverId = v ?? selectedDriverId),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: receiverId,
                  decoration: const InputDecoration(labelText: 'किसने लिया?'),
                  items: [
                    const DropdownMenuItem(value: 'admin', child: Text('Admin / मालिक')),
                    ..._family.map((raw) {
                      final f = Map<String, dynamic>.from(raw as Map);
                      return DropdownMenuItem(
                        value: f['id'].toString(),
                        child: Text('${f['name']} (${f['relation']})'),
                      );
                    }),
                  ],
                  onChanged: (v) {
                    setD(() {
                      receiverId = v ?? 'admin';
                      if (receiverId == 'admin') {
                        receiverType = 'admin';
                        receiverName = 'Admin / मालिक';
                      } else {
                        receiverType = 'family';
                        final m = _family.firstWhere((e) => (e as Map)['id'].toString() == receiverId);
                        receiverName = '${(m as Map)['name']} (${m['relation']})';
                      }
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'राशि (₹) *'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton.icon(
              icon: const Icon(Icons.fingerprint, size: 18),
              label: const Text('वेरिफाई करें'),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );

    final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (ok == true) {
      if (amt <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सही राशि (₹) दर्ज करें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      final verified = await BiometricService.authenticate(
        reason: '$receiverName — ₹${amt.toStringAsFixed(0)} कैश प्राप्ति वेरिफाई करें',
      );
      if (!verified) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('फिंगरप्रिंट वेरिफिकेशन रद्द'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        await ApiClient.post('/handovers', body: {
          'date': _selectedDate,
          'driverId': selectedDriverId,
          'receiverType': receiverType,
          if (receiverType == 'family') 'receiverId': receiverId,
          'receiverName': receiverName,
          'amount': amt,
          'verifiedByBiometric': true,
        });
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('₹${amt.toStringAsFixed(0)} कैश जमा सेव व वेरिफाई हो गया ✓'), backgroundColor: AppColors.success),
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
    final dt = DateTime.parse('$_month-01');
    final daysInMonth = DateTime(dt.year, dt.month + 1, 0).day;
    final summary = Map<String, dynamic>.from((_ledger?['summary'] as Map?) ?? {});
    final driverSummaries = _ledger?['driverSummaries'] as List<dynamic>? ?? [];
    final handovers = _ledger?['handovers'] as List<dynamic>? ?? [];
    final net = (summary['netProfit'] as num?)?.toDouble() ?? 0;

    return RefreshIndicator(
      onRefresh: _load,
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
                final selected = dStr == _selectedDate;
                return InkWell(
                  onTap: () {
                    setState(() => _selectedDate = dStr);
                    _load();
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: selected ? AppColors.primary : AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: selected ? AppColors.darkNavy : AppColors.border),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: selected ? AppColors.darkNavy : AppColors.textSecondary,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 12),

          if (_loading)
            const LoadingView()
          else ...[
            // Daily P&L Summary Banner
            AppCard(
              color: AppColors.darkNavy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$_selectedDate का पूरा हिसाब',
                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _SumItem('कुल कमाई', '₹${summary['totalIncome'] ?? 0}', AppColors.success),
                      _SumItem('कुल खर्च', '₹${summary['totalExpenses'] ?? 0}', AppColors.danger),
                      _SumItem('मुनाफा', '₹${net.toStringAsFixed(0)}', net >= 0 ? AppColors.primary : AppColors.danger),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '💵 कैश आया: ₹${summary['cashReceived'] ?? 0} (खर्च ₹${summary['cashExpenses'] ?? 0})  •  📱 ऑनलाइन: ₹${summary['onlineReceived'] ?? 0} (खर्च ₹${summary['onlineExpenses'] ?? 0})',
                    style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // LEVEL 1: CLEAN DRIVER CARDS (Tap Driver -> Driver Header + Customers -> JCB Bill!)
            Text('आज काम करने वाले ड्राइवर (${driverSummaries.length})',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 8),
            if (driverSummaries.isEmpty)
              const AppCard(
                child: Text('इस तारीख को किसी ड्राइवर का काम दर्ज नहीं है।',
                    style: TextStyle(color: AppColors.textSecondary)),
              )
            else
              ...driverSummaries.map((raw) {
                final d = Map<String, dynamic>.from(raw as Map);
                final name = d['driverName']?.toString() ?? 'Driver';
                final vehs = (d['vehicles'] as List<dynamic>? ?? []).join(', ');
                final workMins = (d['workMinutes'] as num?) ?? 0;
                final breakMins = (d['breakMinutes'] as num?) ?? 0;
                final inc = (d['income'] as num?) ?? 0;
                final exp = (d['expenses'] as num?) ?? 0;
                final cash = (d['cashDeposited'] as num?) ?? 0;
                final disc = (d['discount'] as num?) ?? 0;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    padding: const EdgeInsets.all(14),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DriverDetailScreen(
                          driverId: d['driverId'].toString(),
                          driverName: name,
                          initialDate: _selectedDate,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: AppColors.darkNavy,
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : 'D',
                                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 18),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                  Text(
                                    '${vehs.isNotEmpty ? vehs : 'गाड़ी'} • ${d['jobCount'] ?? 0} ग्राहक',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            if (cash > 0)
                              StatusBadge.success('कैश ₹${cash.toStringAsFixed(0)}')
                            else
                              StatusBadge.warning('कैश बाकी'),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('काम: ${_fmtMinutes(workMins)}${breakMins > 0 ? " (ब्रेक: ${_fmtMinutes(breakMins)})" : ""}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.darkNavy)),
                            Text('कमाई: ₹${inc.toStringAsFixed(0)}',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.success)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('खर्च: ₹${exp.toStringAsFixed(0)}',
                                style: const TextStyle(fontSize: 12, color: AppColors.danger, fontWeight: FontWeight.w700)),
                            if (disc > 0)
                              Text('छूट दी: ₹${disc.toStringAsFixed(0)}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.warning, fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),

            const SizedBox(height: 10),
            // Family Cash Verification Card (Real Action!)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('परिवार सदस्य (कैश वेरिफाई)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      TextButton.icon(
                        icon: const Icon(Icons.person_add, size: 16),
                        label: const Text('जोड़ें'),
                        onPressed: _addFamilyMember,
                      ),
                    ],
                  ),
                  if (_family.isEmpty)
                    const Text('कोई परिवार सदस्य नहीं जुड़ा है।',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _family.map((raw) {
                        final f = Map<String, dynamic>.from(raw as Map);
                        return Chip(
                          avatar: const Icon(Icons.verified_user, size: 16, color: AppColors.success),
                          label: Text('${f['name']} (${f['relation']})'),
                          backgroundColor: AppColors.successLight,
                          deleteIcon: const Icon(Icons.close, size: 16, color: AppColors.danger),
                          onDeleted: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                title: const Text('परिवार सदस्य हटाएं?'),
                                content: Text('क्या "${f['name']}" को कैश वेरिफाई सूची से हटाना है?'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('हटाएं'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm != true) return;
                            try {
                              await ApiClient.delete('/handovers/family/${f['id']}');
                              await _load();
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
                                );
                              }
                            }
                          },
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('ड्राइवर से कैश लें (फिंगरप्रिंट से)'),
                    onPressed: _recordCashReceive,
                  ),
                ],
              ),
            ),

            if (handovers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('आज के कैश जमा रिकॉर्ड (${handovers.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              ...handovers.map((raw) {
                final h = Map<String, dynamic>.from(raw as Map);
                final hid = (h['id'] ?? h['_id'] ?? '').toString();
                final driverName = (h['driverId'] as Map?)?['name']?.toString() ?? '-';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '$driverName → ${h['receiverName']}${h['verifiedByBiometric'] == true ? ' ✓' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text('₹${h['amount']}',
                            style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.success)),
                        if (hid.isNotEmpty)
                          IconButton(
                            tooltip: 'डिलीट बैकअप में भेजें',
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.only(left: 6),
                            icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                            onPressed: () => deleteWithBackup(
                              context,
                              apiPath: '/handovers/$hid',
                              entityType: 'cash_handover',
                              originalId: hid,
                              label: '$driverName कैश जमा ₹${h['amount']}',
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
        ],
      ),
    );
  }
}

class _SumItem extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _SumItem(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 19)),
      ],
    );
  }
}
