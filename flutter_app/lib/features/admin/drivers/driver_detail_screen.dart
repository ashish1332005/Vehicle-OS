import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/photo_viewer_dialog.dart';
import '../../../core/widgets/status_badge.dart';
import '../map/fleet_map_screen.dart';
import 'driver_khata_screen.dart';

/// Clean Table-Based Driver Day Detail Screen:
/// 1. Calendar picker (Yellow = worked days)
/// 2. Table 1: Driver Info Table (Photo, Name, Father, Mobile, JCB, Attendance, Work/Break, Income/Expense/Cash)
/// 3. Table 2: Customers Worked For Today (Photo | Customer & Village | Time | Work | Discount | Bill)
///    -> Tap any Customer row -> Complete Customer Detail Sheet (Photos + 3 Structured Tables + Yellow JCB PDF!)
/// 4. Table 3: Driver Expenses & Upad Table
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
  String _payFilter = 'all'; // all | paid | due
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

  Future<void> _downloadJcbBillPdf(String timerId) async {
    final token = await StorageService.getToken() ?? '';
    final url = '${ApiConfig.apiRoot}/timers/$timerId/jcb-bill-pdf?token=$token';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _downloadBatchA4Pdf(List<String> ids, String layout) async {
    if (ids.isEmpty) return;
    final token = await StorageService.getToken() ?? '';
    final url =
        '${ApiConfig.apiRoot}/timers/batch-bill-pdf?ids=${ids.join(',')}&layout=$layout&token=${Uri.encodeComponent(token)}';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  /// Multi-Bill Checkbox Picker: select ANY bills (today's or whole month's!) and print 2 or 4 per A4 page together!
  Future<void> _openSelectiveBatchPrintSheet(List<dynamic> dayTimers) async {
    List<Map<String, dynamic>> monthTimers = dayTimers
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    bool showAllMonth = false;
    bool loadingMonth = false;
    final selectedIds = monthTimers
        .map((t) => (t['id'] ?? t['_id'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toSet();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final visible = showAllMonth
              ? monthTimers
              : dayTimers.map((e) => Map<String, dynamic>.from(e as Map)).toList();

          Future<void> loadWholeMonth() async {
            if (monthTimers.length > dayTimers.length) {
              setS(() => showAllMonth = true);
              return;
            }
            setS(() {
              showAllMonth = true;
              loadingMonth = true;
            });
            try {
              final res = await ApiClient.get('/timers', query: {'driverId': widget.driverId});
              final allDriverTimers = (res['data'] as List<dynamic>? ?? [])
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList();
              final inMonth = allDriverTimers.where((t) {
                final iso = t['startTime']?.toString() ?? '';
                final dt = DateTime.tryParse(iso);
                if (dt == null) return iso.startsWith(_month);
                final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
                return DateFormat('yyyy-MM').format(ist) == _month;
              }).toList();
              // If selected month (e.g. 1st Jan) has 0 bills yet, show all recent bills instead of empty screen!
              monthTimers = inMonth.isNotEmpty ? inMonth : allDriverTimers;
            } catch (_) {}
            setS(() => loadingMonth = false);
          }

          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              maxChildSize: 0.94,
              builder: (_, scrollCtrl) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('🖨️ बिल चुनकर एक साथ प्रिंट करें',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                      ],
                    ),
                    Row(
                      children: [
                        ChoiceChip(
                          selected: !showAllMonth,
                          selectedColor: AppColors.primary,
                          label: Text('इस दिन के (${dayTimers.length})',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                          onSelected: (_) => setS(() => showAllMonth = false),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          selected: showAllMonth,
                          selectedColor: AppColors.darkNavy,
                          label: Text('पूरे महीने के बिल',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: showAllMonth ? AppColors.primary : AppColors.darkNavy)),
                          onSelected: (_) => loadWholeMonth(),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setS(() {
                            final allVisIds = visible
                                .map((t) => (t['id'] ?? t['_id'] ?? '').toString())
                                .where((s) => s.isNotEmpty)
                                .toList();
                            final allSelected = allVisIds.isNotEmpty && allVisIds.every(selectedIds.contains);
                            if (allSelected) {
                              selectedIds.removeAll(allVisIds);
                            } else {
                              selectedIds.addAll(allVisIds);
                            }
                          }),
                          child: const Text('सभी चुनें/हटाएं', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                    if (loadingMonth) const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 6),
                    Expanded(
                      child: visible.isEmpty
                          ? const Center(child: Text('कोई बिल नहीं मिला।'))
                          : ListView.builder(
                              controller: scrollCtrl,
                              itemCount: visible.length,
                              itemBuilder: (_, i) {
                                final t = visible[i];
                                final tid = (t['id'] ?? t['_id'] ?? '').toString();
                                final party = t['partyId'] is Map ? t['partyId'] as Map : null;
                                final name = (t['customerName']?.toString().isNotEmpty == true)
                                    ? t['customerName'].toString()
                                    : (party?['name']?.toString() ?? t['partyName']?.toString() ?? 'ग्राहक');
                                final village = (t['customerVillage']?.toString().isNotEmpty == true)
                                    ? t['customerVillage'].toString()
                                    : (party?['village']?.toString() ?? t['partyVillage']?.toString() ?? '');
                                final parsedDt = DateTime.tryParse(t['startTime']?.toString() ?? '');
                                final dtStr = parsedDt != null
                                    ? DateFormat('dd MMM yyyy').format(parsedDt.toUtc().add(const Duration(hours: 5, minutes: 30)))
                                    : '';
                                final code = t['billCode']?.toString() ?? '';
                                final bill = _calcBill(t);
                                final checked = selectedIds.contains(tid);
                                return CheckboxListTile(
                                  dense: true,
                                  value: checked,
                                  activeColor: AppColors.darkNavy,
                                  title: Text(
                                    '$name${village.isNotEmpty ? ' ($village)' : ''}',
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                  ),
                                  subtitle: Text(
                                    '$dtStr${code.isNotEmpty ? ' • #$code' : ''} • ₹$bill',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                  onChanged: (v) => setS(() {
                                    if (v == true) {
                                      selectedIds.add(tid);
                                    } else {
                                      selectedIds.remove(tid);
                                    }
                                  }),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'चुने गए बिल: ${selectedIds.length}',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppColors.darkNavy),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(Icons.description_outlined, size: 18),
                        label: const Text('📄 हर बिल अलग पेज पर (1 बिल / A5)',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                        onPressed: selectedIds.isEmpty
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                _downloadBatchA4Pdf(selectedIds.toList(), '1up');
                              },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.darkNavy,
                              minimumSize: const Size(0, 46),
                            ),
                            icon: const Icon(Icons.print_outlined, size: 18),
                            label: const Text('2 बिल / A4', style: TextStyle(fontWeight: FontWeight.w900)),
                            onPressed: selectedIds.isEmpty
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    _downloadBatchA4Pdf(selectedIds.toList(), '2up');
                                  },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.darkNavy,
                              foregroundColor: AppColors.primary,
                              minimumSize: const Size(0, 46),
                            ),
                            icon: const Icon(Icons.grid_view_rounded, size: 18),
                            label: const Text('4 बिल / A4', style: TextStyle(fontWeight: FontWeight.w900)),
                            onPressed: selectedIds.isEmpty
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    _downloadBatchA4Pdf(selectedIds.toList(), '4up');
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openEditBillSheet(Map<String, dynamic> t) async {
    final timerId = (t['id'] ?? t['_id'] ?? '').toString();
    if (timerId.isEmpty) return;
    final party = t['partyId'] as Map?;
    final nameCtrl = TextEditingController(
        text: (t['customerName']?.toString().isNotEmpty == true)
            ? t['customerName'].toString()
            : (party?['name']?.toString() ?? ''));
    final villageCtrl = TextEditingController(
        text: (t['customerVillage']?.toString().isNotEmpty == true)
            ? t['customerVillage'].toString()
            : (party?['village']?.toString() ?? ''));
    final mobCtrl = TextEditingController(
        text: (t['customerMobile']?.toString().isNotEmpty == true)
            ? t['customerMobile'].toString()
            : (party?['mobile']?.toString() ?? ''));
    final workCtrl = TextEditingController(text: t['workName']?.toString() ?? 'JCB कार्य');
    final startReadCtrl = TextEditingController(text: t['startReadingHours']?.toString() ?? '');
    final endReadCtrl = TextEditingController(text: t['endReadingHours']?.toString() ?? '');
    final rateCtrl = TextEditingController(text: (t['agreedRate'] ?? t['rate'] ?? '').toString());
    final discCtrl = TextEditingController(text: ((t['discountAmount'] as num?) ?? 0).toStringAsFixed(0));
    final notesCtrl = TextEditingController(text: t['notes']?.toString() ?? '');
    bool mergeBreaks = false;
    final slots = (t['workSlots'] as List<dynamic>?) ?? [];
    final hasBreaks = ((t['totalBreakMinutes'] as num?) ?? 0) > 0 ||
        slots.any((s) => (s as Map)['type'] == 'break');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('✏️ बिल व समय सुधारें (Pre-Print Edit)', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasBreaks) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.warningLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.warning),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('⏸️ इस बिल के ब्रेक (सिर्फ़ गलत ब्रेक को 1-1 करके हटाएं):',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                        const SizedBox(height: 6),
                        ...List.generate(slots.length, (idx) {
                          final sl = Map<String, dynamic>.from(slots[idx] as Map);
                          if (sl['type'] != 'break') return const SizedBox.shrink();
                          final mins = sl['durationMinutes'] ?? 0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text('ब्रेक #$idx • $mins मिनट',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.danger,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    minimumSize: const Size(0, 30),
                                  ),
                                  icon: const Icon(Icons.delete_outline, size: 16),
                                  label: const Text('यह हटाएं', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                                  onPressed: () async {
                                    Navigator.pop(ctx, false);
                                    try {
                                      await ApiClient.patch('/timers/$timerId/edit-bill', body: {'removeBreakIndex': idx});
                                      await _load();
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('सिर्फ़ चुना हुआ गलत ब्रेक हट गया ✅ (बाकी ब्रेक सुरक्षित)'),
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
                                  },
                                ),
                              ],
                            ),
                          );
                        }),
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: mergeBreaks,
                          title: const Text('सभी ब्रेक एक साथ हटाएं (पूरे समय को काम मानें)',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          onChanged: (v) => setD(() => mergeBreaks = v == true),
                        ),
                      ],
                    ),
                  ),
                ],
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'ग्राहक नाम')),
                const SizedBox(height: 8),
                TextField(controller: villageCtrl, decoration: const InputDecoration(labelText: 'गाँव')),
                const SizedBox(height: 8),
                TextField(controller: mobCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'मोबाइल')),
                const SizedBox(height: 8),
                TextField(controller: workCtrl, decoration: const InputDecoration(labelText: 'कार्य का नाम')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startReadCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'शुरू रीडिंग'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endReadCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'बंद रीडिंग'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: rateCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'रेट (₹/घं)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: discCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'छूट (₹)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'अन्य विवरण / नोट')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('सुधार सेव करें ✓'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      try {
        await ApiClient.patch('/timers/$timerId/edit-bill', body: {
          'customerName': nameCtrl.text.trim(),
          'customerVillage': villageCtrl.text.trim(),
          'customerMobile': mobCtrl.text.trim(),
          'workName': workCtrl.text.trim(),
          if (double.tryParse(startReadCtrl.text.trim()) != null)
            'startReadingHours': double.parse(startReadCtrl.text.trim()),
          if (double.tryParse(endReadCtrl.text.trim()) != null)
            'endReadingHours': double.parse(endReadCtrl.text.trim()),
          if (double.tryParse(rateCtrl.text.trim()) != null) 'rate': double.parse(rateCtrl.text.trim()),
          if (double.tryParse(discCtrl.text.trim()) != null) 'discountAmount': double.parse(discCtrl.text.trim()),
          'notes': notesCtrl.text.trim(),
          if (mergeBreaks) 'mergeAllBreaksToWork': true,
        });
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('बिल व समय सफलतापूर्वक अपडेट हो गया ✅'), backgroundColor: AppColors.success),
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

  Future<void> _openGoogleMaps(num? lat, num? lng) async {
    if (lat == null || lng == null) return;
    final url = 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _showPhotoDialog(String url, String title) {
    showFullPhotoDialog(context, url, title: title);
  }

  int _calcBill(Map<String, dynamic> t) {
    if (t['finalAmount'] != null) {
      return (t['finalAmount'] as num).round();
    }
    final workMins = ((t['totalWorkMinutes'] as num?) ?? (t['durationMinutes'] as num?) ?? 0).toDouble();
    final rate = ((t['agreedRate'] as num?) ?? (t['rate'] as num?) ?? 0).toDouble();
    if (t['billingMode'] == 'per_trip') {
      return (((t['tripsCount'] as num?) ?? 1) * rate).round();
    }
    return ((workMins * rate) / 60).round();
  }

  void _showCustomerDetailSheet(Map<String, dynamic> t) {
    final party = t['partyId'] as Map?;
    final vehicle = t['vehicleId'] as Map?;
    final custName = (t['customerName']?.toString().isNotEmpty == true)
        ? t['customerName'].toString()
        : (party?['name']?.toString() ?? '-');
    final custMob = (t['customerMobile']?.toString().isNotEmpty == true)
        ? t['customerMobile'].toString()
        : (party?['mobile']?.toString() ?? '');
    final custVillage = (t['customerVillage']?.toString().isNotEmpty == true)
        ? t['customerVillage'].toString()
        : (party?['village']?.toString() ?? '-');
    final photo = _photoUrl(t['customerPhotoUrl']?.toString());
    final meterPhoto = _photoUrl(t['meterPhotoUrl']?.toString());
    final slots = (t['workSlots'] as List<dynamic>?) ?? [];
    final workMins = (t['totalWorkMinutes'] as num?) ?? (t['durationMinutes'] as num?) ?? 0;
    final breakMins = (t['totalBreakMinutes'] as num?) ?? 0;
    final lat = (t['endLat'] ?? t['startLat']) as num?;
    final lng = (t['endLng'] ?? t['startLng']) as num?;
    final disc = (t['discountAmount'] as num?) ?? 0;
    final billed = _calcBill(t);
    final timerId = (t['id'] ?? t['_id'] ?? '').toString();
    final billCode = t['billCode']?.toString() ?? '';
    final serial = billCode.isNotEmpty
        ? billCode
        : (t['serialNo']?.toString() ?? (timerId.length >= 4 ? timerId.substring(timerId.length - 4) : timerId));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        top: false,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.88,
          maxChildSize: 0.96,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text('ग्राहक विवरण • पर्ची #$serial',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                ),
                if (timerId.isNotEmpty)
                  IconButton(
                    tooltip: 'काम हटाएं (बैकअप)',
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    onPressed: () async {
                      final ok = await deleteWithBackup(
                        context,
                        apiPath: '/timers/$timerId',
                        entityType: 'timer',
                        originalId: timerId,
                        label: '$custName (पर्ची #$serial • ₹$billed)',
                        onSuccess: _load,
                      );
                      if (ok && ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 8),

            // Photos Row (Customer Photo + Meter Photo — large zoomable!)
            if (photo.isNotEmpty || meterPhoto.isNotEmpty) ...[
              Row(
                children: [
                  if (photo.isNotEmpty)
                    Expanded(
                      child: InkWell(
                        onTap: () => _showPhotoDialog(photo, 'ग्राहक फोटो: $custName'),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                photo,
                                height: 110,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  height: 110,
                                  color: AppColors.background,
                                  child: const Icon(Icons.person, size: 40, color: AppColors.textMuted),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text('ग्राहक फोटो (टच करें)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  if (photo.isNotEmpty && meterPhoto.isNotEmpty) const SizedBox(width: 10),
                  if (meterPhoto.isNotEmpty)
                    Expanded(
                      child: InkWell(
                        onTap: () => _showPhotoDialog(meterPhoto, 'मीटर फोटो'),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                meterPhoto,
                                height: 110,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  height: 110,
                                  color: AppColors.background,
                                  child: const Icon(Icons.speed, size: 40, color: AppColors.textMuted),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text('मीटर फोटो (टच करें)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],

            // TABLE 1: Customer & Work Info Table
            _InfoTable(
              title: 'ग्राहक व काम की जानकारी',
              rows: [
                ('ग्राहक नाम', custName),
                ('गाँव', custVillage),
                ('मोबाइल नंबर', custMob.isNotEmpty ? custMob : '-'),
                ('गाड़ी / मशीन', '${vehicle?['name'] ?? '-'} (${vehicle?['registrationNo'] ?? '-'})'),
                ('कार्य का नाम', t['workName']?.toString() ?? 'JCB कार्य'),
                ('रिडिंग (घंटे)', '${t['startReadingHours'] ?? '-'} → ${t['endReadingHours'] ?? '-'}'),
                if ((t['location']?.toString() ?? '').isNotEmpty) ('स्थान', t['location'].toString()),
              ],
            ),
            const SizedBox(height: 12),

            // TABLE 2: JCB-2011 चालू / बन्द / कुल / प्रकार Table
            Container(
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.darkNavy, width: 1.2),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
                    ),
                    child: const Row(
                      children: [
                        Expanded(flex: 3, child: Text('चालू', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        Expanded(flex: 3, child: Text('बन्द', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        Expanded(flex: 2, child: Text('कुल', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        Expanded(flex: 2, child: Text('प्रकार', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                      ],
                    ),
                  ),
                  if (slots.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(flex: 3, child: Text(_formatIstTime(t['startTime']), style: const TextStyle(fontSize: 12))),
                          Expanded(flex: 3, child: Text(t['endTime'] != null ? _formatIstTime(t['endTime']) : 'चालू', style: const TextStyle(fontSize: 12))),
                          Expanded(flex: 2, child: Text(_formatMinutes(workMins), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                          const Expanded(flex: 2, child: Text('काम', style: TextStyle(fontSize: 12))),
                        ],
                      ),
                    )
                  else
                    ...slots.map((raw) {
                      final sl = Map<String, dynamic>.from(raw as Map);
                      final isBreak = sl['type'] == 'break';
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
                        decoration: BoxDecoration(
                          color: isBreak ? Colors.white70 : Colors.transparent,
                          border: const Border(top: BorderSide(color: AppColors.border)),
                        ),
                        child: Row(
                          children: [
                            Expanded(flex: 3, child: Text(_formatIstTime(sl['startTime']), style: const TextStyle(fontSize: 12))),
                            Expanded(flex: 3, child: Text(sl['endTime'] != null ? _formatIstTime(sl['endTime']) : 'चालू', style: const TextStyle(fontSize: 12))),
                            Expanded(flex: 2, child: Text(_formatMinutes(sl['durationMinutes'] as num?), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                            Expanded(
                              flex: 2,
                              child: Text(
                                isBreak ? 'ब्रेक' : 'काम',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: isBreak ? AppColors.warning : AppColors.success,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                    decoration: const BoxDecoration(
                      color: AppColors.darkNavy,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('टोटल काम: ${_formatMinutes(workMins)}',
                            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900)),
                        if (breakMins > 0)
                          Text('ब्रेक: ${_formatMinutes(breakMins)}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // TABLE 3: Billing & Discount Table
            _InfoTable(
              title: 'बिल और छूट हिसाब',
              rows: [
                ('एडमिन अधिकतम रेट', '₹${t['maxRate'] ?? t['rate'] ?? 0}'),
                ('ड्राइवर तय रेट', '₹${t['agreedRate'] ?? t['rate'] ?? 0}'),
                ('छूट (Discount)', disc > 0 ? '- ₹${disc.toStringAsFixed(0)}' : '₹0'),
                ('अंतिम बिल राशि', '₹$billed'),
                if (((t['paidAmount'] as num?) ?? 0) > 0)
                  ('जमा हुआ (Paid)', '₹${((t['paidAmount'] as num?) ?? 0).round()}'),
                if (billed - ((t['paidAmount'] as num?) ?? 0).round() > 0)
                  ('शेष बाकी (Due)', '₹${(billed - ((t['paidAmount'] as num?) ?? 0).round()).clamp(0, 99999999)}')
                else if (billed > 0)
                  ('स्थिति', '🟢 पूरा वसूल ✓'),
              ],
            ),
            const SizedBox(height: 12),

            // Action Buttons
            Row(
              children: [
                if (custMob.isNotEmpty) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.call, color: AppColors.success),
                      label: const Text('कॉल'),
                      onPressed: () => _call(custMob),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (lat != null && lng != null) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.location_on, color: AppColors.danger),
                      label: const Text('मैप'),
                      onPressed: () => _openGoogleMaps(lat, lng),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.map_outlined, color: AppColors.darkNavy),
                    label: const Text('रूट'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('लाइव मैप व रूट')),
                            body: const FleetMapScreen(),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                side: const BorderSide(color: AppColors.darkNavy, width: 1.4),
              ),
              icon: const Icon(Icons.edit_note_rounded, color: AppColors.darkNavy),
              label: const Text('✏️ प्रिंट से पहले बिल / समय सुधारें',
                  style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
              onPressed: () async {
                Navigator.pop(ctx);
                await _openEditBillSheet(t);
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.darkNavy,
                      minimumSize: const Size(0, 50),
                    ),
                    icon: const Icon(Icons.picture_as_pdf, size: 18),
                    label: const Text('1 बिल (A5)', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                    onPressed: () => _downloadJcbBillPdf(timerId),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.darkNavy,
                      foregroundColor: AppColors.primary,
                      minimumSize: const Size(0, 50),
                    ),
                    icon: const Icon(Icons.print, size: 18),
                    label: const Text('2 कॉपी / A4', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                    onPressed: () => _downloadBatchA4Pdf([timerId], '2copy'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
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
    final expenses = _data?['expenses'] as List<dynamic>? ?? [];
    final advances = _data?['advances'] as List<dynamic>? ?? [];
    final handovers = _data?['handovers'] as List<dynamic>? ?? [];

    final drvPhoto = _photoUrl(driver['photoUrl']?.toString());
    final assignedVeh = (driver['assignedVehicleId'] as Map?)?['name']?.toString() ?? '-';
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
          TextButton.icon(
            icon: const Icon(Icons.menu_book_outlined, color: AppColors.darkNavy, size: 18),
            label: const Text('खाताबही', style: TextStyle(color: AppColors.darkNavy, fontWeight: FontWeight.w900, fontSize: 12)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DriverKhataScreen(
                  driverId: widget.driverId,
                  driverName: widget.driverName,
                ),
              ),
            ),
          ),
          if ((driver['mobile']?.toString() ?? '').isNotEmpty)
            IconButton(
              tooltip: 'Call Driver',
              icon: const Icon(Icons.call, color: AppColors.success),
              onPressed: () => _call(driver['mobile']?.toString()),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 56),
          children: [
            // Month switcher + compact calendar
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
                  Text(DateFormat('MMMM yyyy').format(dt),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
                ],
              ),
            ),
            const SizedBox(height: 8),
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
                      width: 38,
                      height: 38,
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
            const SizedBox(height: 14),

            if (_loading)
              const LoadingView()
            else ...[
              // TABLE 1: DRIVER INFO & DAILY SUMMARY TABLE
              AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        InkWell(
                          onTap: drvPhoto.isNotEmpty
                              ? () => _showPhotoDialog(drvPhoto, widget.driverName)
                              : null,
                          child: CircleAvatar(
                            radius: 26,
                            backgroundColor: AppColors.darkNavy,
                            backgroundImage: drvPhoto.isNotEmpty ? NetworkImage(drvPhoto) : null,
                            child: drvPhoto.isEmpty
                                ? Text(
                                    widget.driverName.isNotEmpty ? widget.driverName[0].toUpperCase() : 'D',
                                    style: const TextStyle(color: AppColors.primary, fontSize: 20, fontWeight: FontWeight.w800),
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.driverName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                              if ((driver['fatherName']?.toString() ?? '').isNotEmpty)
                                Text('पिता: ${driver['fatherName']}',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              Text('${driver['mobile'] ?? '-'} • गाड़ी: $assignedVeh',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            ],
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
                            if (_selectedDate.compareTo(todayStr) > 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('आने वाली तारीख़ ($_selectedDate) की हाज़िरी नहीं लग सकती।'),
                                  backgroundColor: AppColors.danger,
                                ),
                              );
                              return;
                            }
                            final picked = await showDialog<String>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                title: Text('हाज़िरी बदलें ($_selectedDate)',
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
                                        onPressed: () => Navigator.pop(ctx, 'full'),
                                        child: const Text('✅ हाज़िर (Full Day)', style: TextStyle(fontWeight: FontWeight.w900)),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning, foregroundColor: Colors.white),
                                        onPressed: () => Navigator.pop(ctx, 'half'),
                                        child: const Text('🟡 आधा दिन (Half Day)', style: TextStyle(fontWeight: FontWeight.w900)),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
                                        onPressed: () => Navigator.pop(ctx, 'absent'),
                                        child: const Text('❌ अनुपस्थित (Absent)', style: TextStyle(fontWeight: FontWeight.w900)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                            if (picked != null) {
                              await ApiClient.post('/drivers/attendance/bulk', body: {
                                'date': _selectedDate,
                                'records': [
                                  {'driverId': widget.driverId, 'status': picked}
                                ],
                              });
                              await _load();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('$_selectedDate की हाज़िरी अपडेट हो गई ✅'), backgroundColor: AppColors.success),
                                );
                              }
                            }
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              attStatus == 'full'
                                  ? StatusBadge.success('$attLabel ✏️')
                                  : attStatus == 'absent'
                                      ? StatusBadge.danger('$attLabel ✏️')
                                      : StatusBadge.warning('$attLabel ✏️'),
                              const SizedBox(height: 2),
                              const Text('बदलने को टच करें',
                                  style: TextStyle(fontSize: 9, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _InfoTable(
                      title: '$_selectedDate — ड्राइवर हिसाब टेबल',
                      rows: [
                        ('कुल काम समय', _formatMinutes(summary['totalMinutes'] as num?)),
                        ('कुल कमाई (बिल)', '₹${summary['totalIncome'] ?? 0}'),
                        ('ड्राइवर खर्च', '₹${summary['totalExpenses'] ?? 0}'),
                        ('उपाड़ / कैश जमा', 'उपाड़ ₹${summary['totalAdvance'] ?? 0} • जमा ₹${summary['totalHandover'] ?? 0}'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // TABLE 2: CUSTOMERS TABLE FOR SELECTED DAY (With 1-Tap Paid / Unpaid Filter!)
              Text('उस दिन के ग्राहक (${timers.length}) — पूरी जानकारी के लिए ग्राहक पर टच करें',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Row(
                children: [
                  ('all', 'सभी'),
                  ('paid', '🟢 पैसे मिले'),
                  ('due', '🔴 पैसे बाकी'),
                ].map((f) {
                  final sel = _payFilter == f.$1;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        selected: sel,
                        selectedColor: AppColors.darkNavy,
                        label: Center(
                          child: Text(
                            f.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: sel ? AppColors.primary : AppColors.text,
                            ),
                          ),
                        ),
                        onSelected: (_) => setState(() => _payFilter = f.$1),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              if (timers.isNotEmpty) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.darkNavy,
                      foregroundColor: AppColors.primary,
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.checklist_rounded, size: 20),
                    label: const Text('🖨️ बिल चुनकर एक साथ प्रिंट करें (2 या 4 / A4)',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                    onPressed: () => _openSelectiveBatchPrintSheet(timers),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Builder(builder: (_) {
                final filteredTimers = timers.where((raw) {
                  final t = Map<String, dynamic>.from(raw as Map);
                  final st = t['paymentStatus']?.toString() ?? 'unpaid';
                  final isPaid = st == 'paid_cash' || st == 'paid_online';
                  if (_payFilter == 'paid') return isPaid;
                  if (_payFilter == 'due') return !isPaid;
                  return true;
                }).toList();
                if (filteredTimers.isEmpty) {
                  return const AppCard(
                    child: Text('इस फ़िल्टर में कोई काम दर्ज नहीं है।', style: TextStyle(color: AppColors.textSecondary)),
                  );
                }
                return Container(
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      showCheckboxColumn: false,
                      headingRowColor: WidgetStateProperty.all(AppColors.primaryLight),
                      columnSpacing: 14,
                      horizontalMargin: 10,
                      columns: const [
                        DataColumn(label: Text('फोटो', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        DataColumn(label: Text('ग्राहक व गाँव', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        DataColumn(label: Text('समय', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        DataColumn(label: Text('काम', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        DataColumn(label: Text('स्थिति', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        DataColumn(label: Text('बिल', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                        DataColumn(label: Text('हटाएं', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                      ],
                      rows: filteredTimers.map((raw) {
                        final t = Map<String, dynamic>.from(raw as Map);
                        final party = t['partyId'] as Map?;
                        final custName = (t['customerName']?.toString().isNotEmpty == true)
                            ? t['customerName'].toString()
                            : (party?['name']?.toString() ?? '-');
                        final custVillage = (t['customerVillage']?.toString().isNotEmpty == true)
                            ? t['customerVillage'].toString()
                            : (party?['village']?.toString() ?? '');
                        final photo = _photoUrl(t['customerPhotoUrl']?.toString());
                        final workMins = (t['totalWorkMinutes'] as num?) ?? (t['durationMinutes'] as num?) ?? 0;
                        final bill = _calcBill(t);
                        final rowTimerId = (t['id'] ?? t['_id'] ?? '').toString();
                        final rowBillCode = t['billCode']?.toString() ?? '';
                        final payStatus = t['paymentStatus']?.toString() ?? 'unpaid';
                        final paidAmt = ((t['paidAmount'] as num?) ?? 0).round();
                        final dueAmt = (bill - paidAmt).clamp(0, 99999999);
                        final isPaid = payStatus == 'paid_cash' || payStatus == 'paid_online' || (bill > 0 && dueAmt == 0);
                        final isPartial = !isPaid && (payStatus == 'partial' || paidAmt > 0);

                        return DataRow(
                          onSelectChanged: (_) => _showCustomerDetailSheet(t),
                          cells: [
                            DataCell(
                              photo.isNotEmpty
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: Image.network(photo, width: 34, height: 34, fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Icon(Icons.person, size: 22)),
                                    )
                                  : const CircleAvatar(radius: 16, child: Icon(Icons.person, size: 16)),
                            ),
                            DataCell(Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(custName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                if (custVillage.isNotEmpty || rowBillCode.isNotEmpty)
                                  Text(
                                    [if (rowBillCode.isNotEmpty) '#$rowBillCode', if (custVillage.isNotEmpty) custVillage]
                                        .join(' • '),
                                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                  ),
                              ],
                            )),
                            DataCell(Text(
                              '${_formatIstTime(t['startTime'])}\n→ ${t['status'] == 'running' ? 'चालू' : _formatIstTime(t['endTime'])}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                            )),
                            DataCell(Text(_formatMinutes(workMins), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                            DataCell(
                              isPaid
                                  ? StatusBadge.success(payStatus == 'paid_online' ? 'UPI ✓' : 'कैश ✓')
                                  : isPartial
                                      ? StatusBadge.warning('आंशिक')
                                      : StatusBadge.danger('बाकी'),
                            ),
                            DataCell(Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('₹$bill',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                        color: isPaid ? AppColors.success : AppColors.danger)),
                                if (isPartial)
                                  Text(
                                    'जमा ₹$paidAmt • बाकी ₹$dueAmt',
                                    style: const TextStyle(
                                        fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
                                  ),
                              ],
                            )),
                            DataCell(
                              rowTimerId.isEmpty
                                  ? const SizedBox.shrink()
                                  : IconButton(
                                      tooltip: 'डिलीट बैकअप में भेजें',
                                      constraints: const BoxConstraints(),
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                                      onPressed: () => deleteWithBackup(
                                        context,
                                        apiPath: '/timers/$rowTimerId',
                                        entityType: 'timer',
                                        originalId: rowTimerId,
                                        label: '$custName (₹$bill)',
                                        onSuccess: _load,
                                      ),
                                    ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
              }),

              // TABLE 3: EXPENSES & CASH HANDOVERS TABLE
              if (expenses.isNotEmpty || advances.isNotEmpty || handovers.isNotEmpty) ...[
                const SizedBox(height: 16),
                _InfoTable(
                  title: 'खर्च, उपाड़ व कैश जमा',
                  rows: [
                    ...expenses.map((raw) {
                      final e = Map<String, dynamic>.from(raw as Map);
                      return ('खर्च: ${e['categoryKey']} (${(e['vehicleId'] as Map?)?['name'] ?? ''})', '₹${e['amount']} (${e['paymentMode']?.toString().toUpperCase() ?? ''})');
                    }),
                    ...advances.map((raw) {
                      final a = Map<String, dynamic>.from(raw as Map);
                      return ('उपाड़ / एडवांस', '₹${a['amount']}');
                    }),
                    ...handovers.map((raw) {
                      final h = Map<String, dynamic>.from(raw as Map);
                      return ('कैश जमा → ${h['receiverName']}${h['verifiedByBiometric'] == true ? ' ✓' : ''}', '₹${h['amount']}');
                    }),
                  ],
                ),
              ],
            ],
          ],
        ),
        ),
      ),
    );
  }
}

class _InfoTable extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  const _InfoTable({required this.title, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: AppColors.darkNavy,
              borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
            ),
            child: Text(title,
                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 13)),
          ),
          ...rows.asMap().entries.map((entry) {
            final idx = entry.key;
            final r = entry.value;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: idx.isEven ? Colors.white : AppColors.background,
                border: const Border(top: BorderSide(color: AppColors.border, width: 0.6)),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(r.$1, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                  ),
                  Expanded(
                    flex: 5,
                    child: Text(r.$2,
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
