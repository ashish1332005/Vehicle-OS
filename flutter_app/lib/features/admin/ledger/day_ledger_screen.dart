import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/biometric_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../drivers/driver_detail_screen.dart';

/// KhataBook-style Day Ledger & Family Fingerprint Cash Handover Management (Admin).
/// Tap any date on the calendar to inspect ALL drivers' work, Income, Expenses,
/// Net Profit/Loss, and Biometric-Verified Cash Handovers for that exact day.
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

  String _formatIstTime(dynamic iso) {
    if (iso == null) return '-';
    final dt = DateTime.tryParse(iso.toString());
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  String _photoUrl(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    return '${ApiConfig.baseUrl}$raw';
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

  Future<void> _addFamilyMember() async {
    final nameCtrl = TextEditingController();
    final relCtrl = TextEditingController(text: 'Family');
    final mobCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('परिवार सदस्य जोड़ें (कैश वेरिफाई हेतु)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'नाम *')),
            const SizedBox(height: 10),
            TextField(controller: relCtrl, decoration: const InputDecoration(labelText: 'रिश्ता (उदा. भाई, पिता, पत्नी)')),
            const SizedBox(height: 10),
            TextField(controller: mobCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'मोबाइल नंबर')),
          ],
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
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      await ApiClient.post('/handovers/family', body: {
        'name': nameCtrl.text.trim(),
        'relation': relCtrl.text.trim(),
        'mobile': mobCtrl.text.trim().isEmpty ? null : mobCtrl.text.trim(),
        'fingerprintEnabled': true,
      });
      await _load();
    }
  }

  Future<void> _verifyAndRecordHandover() async {
    final verified = await BiometricService.authenticate(reason: 'कैश जमा पुष्टि के लिए फिंगरप्रिंट लगाएं');
    if (!verified) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('फिंगरप्रिंट वेरिफिकेशन रद्द/असफल'), backgroundColor: AppColors.danger),
        );
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('फिंगरप्रिंट वेरिफाई हो गया ✓'), backgroundColor: AppColors.success),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.parse('$_month-01');
    final daysInMonth = DateTime(dt.year, dt.month + 1, 0).day;
    final summary = Map<String, dynamic>.from((_ledger?['summary'] as Map?) ?? {});
    final timers = _ledger?['timers'] as List<dynamic>? ?? [];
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
            // KhataBook Daily Summary Banner
            AppCard(
              color: AppColors.darkNavy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$_selectedDate का खाता-बही हिसाब',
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
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Family Fingerprint Verifiers
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('कैश वेरिफाई (परिवार सदस्य)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      TextButton.icon(
                        icon: const Icon(Icons.person_add, size: 16),
                        label: const Text('जोड़ें'),
                        onPressed: _addFamilyMember,
                      ),
                    ],
                  ),
                  if (_family.isEmpty)
                    const Text('कोई परिवार सदस्य नहीं जुड़ा है।', style: TextStyle(color: AppColors.textSecondary, fontSize: 12))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _family.map((raw) {
                        final f = Map<String, dynamic>.from(raw as Map);
                        return Chip(
                          avatar: const Icon(Icons.fingerprint, size: 16, color: AppColors.success),
                          label: Text('${f['name']} (${f['relation']})'),
                          backgroundColor: AppColors.successLight,
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.fingerprint, color: AppColors.success),
                    label: const Text('फिंगरप्रिंट से कैश वेरिफाई टेस्ट करें'),
                    onPressed: _verifyAndRecordHandover,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Text('आज के ड्राइवर काम (${timers.length})',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 6),
            ...timers.map((raw) {
              final t = Map<String, dynamic>.from(raw as Map);
              final isLower = t['isLowerRate'] == true;
              final drv = t['driverId'] as Map?;
              final drvId = drv?['id']?.toString() ?? drv?['_id']?.toString() ?? '';
              final drvName = drv?['name']?.toString() ?? '-';
              final vehName = (t['vehicleId'] as Map?)?['name']?.toString() ?? '-';
              final startTxt = _formatIstTime(t['startTime']);
              final endTxt = t['status'] == 'running' ? 'चल रहा है' : _formatIstTime(t['endTime']);
              final photo = _photoUrl(t['customerPhotoUrl']?.toString());

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  onTap: drvId.isNotEmpty
                      ? () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DriverDetailScreen(
                                driverId: drvId,
                                driverName: drvName,
                                initialDate: _selectedDate,
                              ),
                            ),
                          )
                      : null,
                  child: Row(
                    children: [
                      if (photo.isNotEmpty) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            photo,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$drvName • $vehName',
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(
                              '$startTxt → $endTxt',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.darkNavy,
                              ),
                            ),
                            Text('ग्राहक: ${t['customerName'] ?? (t['partyId'] as Map?)?['name'] ?? '-'} ${t['customerMobile'] ?? ''}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      if (isLower)
                        StatusBadge.warning(
                          ((t['discountAmount'] as num?) ?? 0) > 0
                              ? 'छूट ₹${(t['discountAmount'] as num).toStringAsFixed(0)}'
                              : 'कम रेट',
                        )
                      else
                        StatusBadge.success(t['status']?.toString().toUpperCase() ?? ''),
                    ],
                  ),
                ),
              );
            }),

            if (handovers.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('कैश जमा रिकॉर्ड (${handovers.length})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              ...handovers.map((raw) {
                final h = Map<String, dynamic>.from(raw as Map);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${(h['driverId'] as Map?)?['name'] ?? '-'} → ${h['receiverName']}'),
                        Text('₹${h['amount']}', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.success)),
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
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 20)),
      ],
    );
  }
}
