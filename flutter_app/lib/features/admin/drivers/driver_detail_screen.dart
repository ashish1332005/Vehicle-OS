import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/status_badge.dart';

/// Complete date-wise Admin view for a single Driver:
/// Calendar picker highlighting worked days -> exact Start/Stop times (IST),
/// customer details + photo (zoomable), expenses, rent entries, advances & handovers.
class DriverDetailScreen extends StatefulWidget {
  final String driverId;
  final String driverName;
  final String? initialDate;

  const DriverDetailScreen({
    super.key,
    required this.driverId,
    required this.driverName,
    this.initialDate,
  });

  @override
  State<DriverDetailScreen> createState() => _DriverDetailScreenState();
}

class _DriverDetailScreenState extends State<DriverDetailScreen> {
  late String _selectedDate;
  late String _month;
  Map<String, dynamic>? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
    _month = _selectedDate.substring(0, 7);
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get(
        '/drivers/${widget.driverId}/day-detail',
        query: {'date': _selectedDate},
      );
      _data = res;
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

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() {
      _month = DateFormat('yyyy-MM').format(next);
      _selectedDate = '$_month-01';
    });
    _load();
  }

  String _formatIstTime(dynamic iso) {
    if (iso == null) return '-';
    final dt = DateTime.tryParse(iso.toString());
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  String _formatMinutes(num? mins) {
    final m = (mins ?? 0).round();
    if (m <= 0) return '0 मि';
    final h = m ~/ 60;
    final rem = m % 60;
    if (h == 0) return '$rem मि';
    if (rem == 0) return '$h घं';
    return '$h घं $rem मि';
  }

  String _photoUrl(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    return '${ApiConfig.baseUrl}$raw';
  }

  Future<void> _call(String? mobile) async {
    if (mobile == null || mobile.trim().isEmpty) return;
    await launchUrl(Uri.parse('tel:${mobile.trim()}'));
  }

  void _showPhotoDialog(String url, String title) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(title, style: const TextStyle(fontSize: 15)),
              leading: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
            ),
            InteractiveViewer(
              child: Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Icon(Icons.broken_image, color: Colors.white54, size: 60),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.parse('$_month-01');
    final daysInMonth = DateTime(dt.year, dt.month + 1, 0).day;
    final workedDates = ((_data?['workedDates'] as List<dynamic>?) ?? []).map((e) => e.toString()).toSet();
    final summary = Map<String, dynamic>.from((_data?['summary'] as Map?) ?? {});
    final driver = Map<String, dynamic>.from((_data?['driver'] as Map?) ?? {});
    final attendance = _data?['attendance'] as Map?;
    final timers = _data?['timers'] as List<dynamic>? ?? [];
    final rents = _data?['rents'] as List<dynamic>? ?? [];
    final expenses = _data?['expenses'] as List<dynamic>? ?? [];
    final advances = _data?['advances'] as List<dynamic>? ?? [];
    final handovers = _data?['handovers'] as List<dynamic>? ?? [];

    final attStatus = attendance?['status']?.toString();
    final attLabel = attStatus == 'full'
        ? 'हाज़िर (Full)'
        : attStatus == 'half'
            ? 'आधा दिन (Half)'
            : attStatus == 'absent'
                ? 'अनुपस्थित'
                : 'हाज़िरी नहीं लगी';

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.driverName, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if ((driver['mobile']?.toString() ?? '').isNotEmpty)
            IconButton(
              tooltip: 'Call Driver',
              icon: const Icon(Icons.call, color: AppColors.success),
              onPressed: () => _call(driver['mobile']?.toString()),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // Month switcher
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
            const SizedBox(height: 8),

            // Date Calendar grid (Yellow = active work/expense day)
            AppCard(
              padding: const EdgeInsets.all(10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(daysInMonth, (i) {
                  final day = i + 1;
                  final dStr = '$_month-${day.toString().padLeft(2, '0')}';
                  final worked = workedDates.contains(dStr);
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
                        color: selected
                            ? AppColors.darkNavy
                            : worked
                                ? AppColors.primary
                                : AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: selected ? AppColors.darkNavy : AppColors.border),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$day',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? Colors.white
                              : worked
                                  ? AppColors.darkNavy
                                  : AppColors.textSecondary,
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
              // Day Summary Header Card
              AppCard(
                color: AppColors.darkNavy,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('$_selectedDate का पूरा रिकॉर्ड',
                            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 15)),
                        attStatus == 'full'
                            ? StatusBadge.success(attLabel)
                            : attStatus == 'absent'
                                ? StatusBadge.danger(attLabel)
                                : StatusBadge.warning(attLabel),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _MiniStat('कुल समय', _formatMinutes(summary['totalMinutes'] as num?), AppColors.primary),
                        _MiniStat('कमाई', '₹${summary['totalIncome'] ?? 0}', AppColors.success),
                        _MiniStat('खर्च', '₹${summary['totalExpenses'] ?? 0}', AppColors.danger),
                        _MiniStat('उपाड़/जमा', '₹${summary['totalAdvance'] ?? 0}', Colors.white),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // WORK SESSIONS (Exact Start → Stop time + Customer Photo & Details)
              Text('काम और ग्राहक विवरण (${timers.length})',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (timers.isEmpty)
                const AppCard(child: Text('इस तारीख को कोई लाइव काम रिकॉर्ड नहीं है।',
                    style: TextStyle(color: AppColors.textSecondary)))
              else
                ...timers.map((raw) {
                  final t = Map<String, dynamic>.from(raw as Map);
                  final party = t['partyId'] as Map?;
                  final vehicle = t['vehicleId'] as Map?;
                  final isRunning = t['status'] == 'running';
                  final isLower = t['isLowerRate'] == true;
                  final startTxt = _formatIstTime(t['startTime']);
                  final endTxt = isRunning ? 'चल रहा है' : _formatIstTime(t['endTime']);
                  final custName = (t['customerName']?.toString().isNotEmpty == true)
                      ? t['customerName'].toString()
                      : (party?['name']?.toString() ?? '-');
                  final custMob = (t['customerMobile']?.toString().isNotEmpty == true)
                      ? t['customerMobile'].toString()
                      : (party?['mobile']?.toString() ?? '');
                  final custVillage = party?['village']?.toString() ?? '';
                  final photo = _photoUrl(t['customerPhotoUrl']?.toString());

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Time banner
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: isRunning ? AppColors.successLight : AppColors.primaryLight,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.access_time_filled,
                                    size: 18, color: isRunning ? AppColors.success : AppColors.darkNavy),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '$startTxt  →  $endTxt',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.darkNavy,
                                    ),
                                  ),
                                ),
                                Text(
                                  isRunning ? 'चालू' : _formatMinutes(t['durationMinutes'] as num?),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: isRunning ? AppColors.success : AppColors.darkNavy,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Customer Photo thumbnail
                              if (photo.isNotEmpty) ...[
                                InkWell(
                                  onTap: () => _showPhotoDialog(photo, 'ग्राहक: $custName'),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(
                                      photo,
                                      width: 68,
                                      height: 68,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 68,
                                        height: 68,
                                        color: AppColors.background,
                                        child: const Icon(Icons.person, color: AppColors.textMuted),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('ग्राहक: $custName',
                                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                    if (custVillage.isNotEmpty)
                                      Text('गांव: $custVillage',
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                    if (custMob.isNotEmpty)
                                      InkWell(
                                        onTap: () => _call(custMob),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 2),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.call, size: 14, color: AppColors.success),
                                              const SizedBox(width: 4),
                                              Text(custMob,
                                                  style: const TextStyle(
                                                      color: AppColors.success,
                                                      fontWeight: FontWeight.w700,
                                                      fontSize: 13)),
                                            ],
                                          ),
                                        ),
                                      ),
                                    Text(
                                      'गाड़ी: ${vehicle?['name'] ?? '-'} • फेरे: ${t['tripsCount'] ?? 1}',
                                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                    ),
                                    if ((t['location']?.toString() ?? '').isNotEmpty)
                                      Text('स्थान: ${t['location']}',
                                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  ],
                                ),
                              ),
                              if (isLower) StatusBadge.warning('कम रेट'),
                            ],
                          ),
                          if (t['agreedRate'] != null || t['maxRate'] != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: isLower ? AppColors.dangerLight : AppColors.background,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'तय रेट: ₹${t['agreedRate'] ?? t['rate'] ?? '-'}  /  एडमिन रेट: ₹${t['maxRate'] ?? '-'}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: isLower ? AppColors.danger : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  if (isLower && ((t['discountAmount'] as num?) ?? 0) > 0)
                                    Text(
                                      'छूट: ₹${(t['discountAmount'] as num).toStringAsFixed(0)}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.danger,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if ((t['meterPhotoUrl']?.toString() ?? '').isNotEmpty) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () => _showPhotoDialog(_photoUrl(t['meterPhotoUrl']?.toString()), 'मीटर फोटो'),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.speed, size: 16, color: AppColors.darkNavy),
                                  const SizedBox(width: 6),
                                  const Text('मीटर फोटो देखें',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.darkNavy,
                                        decoration: TextDecoration.underline,
                                      )),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),

              // EXPENSES
              const SizedBox(height: 12),
              Text('ड्राइवर खर्च (${expenses.length})',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (expenses.isEmpty)
                const AppCard(child: Text('इस तारीख को कोई खर्च दर्ज नहीं है।',
                    style: TextStyle(color: AppColors.textSecondary)))
              else
                ...expenses.map((raw) {
                  final e = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(e['categoryKey']?.toString() ?? 'Expense',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  '${(e['vehicleId'] as Map?)?['name'] ?? 'सामान्य'} • ${e['paymentMode']?.toString().toUpperCase() ?? ''}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                if ((e['description']?.toString() ?? '').isNotEmpty)
                                  Text(e['description'].toString(), style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                          Text('₹${e['amount'] ?? 0}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.danger)),
                        ],
                      ),
                    ),
                  );
                }),

              // RENT ENTRIES
              if (rents.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('किराया बिल एंट्री (${rents.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                ...rents.map((raw) {
                  final r = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${(r['partyId'] as Map?)?['name'] ?? '-'}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text('${(r['vehicleId'] as Map?)?['name'] ?? '-'} • ${r['billingMode']}',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          Text('₹${r['totalAmount'] ?? 0}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.success)),
                        ],
                      ),
                    ),
                  );
                }),
              ],

              // ADVANCES & CASH HANDOVERS
              if (advances.isNotEmpty || handovers.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('उपाड़ और कैश जमा', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                ...advances.map((raw) {
                  final a = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('उपाड़ / एडवांस', style: TextStyle(fontWeight: FontWeight.w700)),
                          Text('₹${a['amount'] ?? 0}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.warning)),
                        ],
                      ),
                    ),
                  );
                }),
                ...handovers.map((raw) {
                  final h = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'कैश जमा → ${h['receiverName'] ?? '-'}${h['verifiedByBiometric'] == true ? ' (FP ✓)' : ''}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text('₹${h['amount'] ?? 0}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.success)),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniStat(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 15)),
      ],
    );
  }
}
