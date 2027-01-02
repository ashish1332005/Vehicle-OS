import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/photo_viewer_dialog.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../models/vehicle_model.dart';
import '../service/service_form_screen.dart';
import 'vehicle_form_screen.dart';

class VehicleDetailScreen extends StatefulWidget {
  final VehicleModel vehicle;
  const VehicleDetailScreen({super.key, required this.vehicle});

  @override
  State<VehicleDetailScreen> createState() => _VehicleDetailScreenState();
}

class _VehicleDetailScreenState extends State<VehicleDetailScreen> {
  Map<String, dynamic>? _monthlyUsage;
  Map<String, dynamic>? _meterAudit;
  Map<String, dynamic>? _fuelAudit;
  List<Map<String, dynamic>> _dailyAudit = [];
  List<Map<String, dynamic>> _meterEntries = [];
  List<dynamic> _bookings = [];
  bool _loadingUsage = false;

  @override
  void initState() {
    super.initState();
    _loadMonthlyUsage();
    _loadMeterLog();
    _loadBookings();
  }

  Future<void> _loadMeterLog() async {
    try {
      final res = await ApiClient.get('/vehicles/${widget.vehicle.id}/meter-log');
      final d = res['data'] as Map<String, dynamic>? ?? {};
      if (mounted) {
        setState(() {
          _meterAudit = d['audit'] is Map ? Map<String, dynamic>.from(d['audit'] as Map) : null;
          _fuelAudit = d['fuel'] is Map ? Map<String, dynamic>.from(d['fuel'] as Map) : null;
          _dailyAudit = (d['dailyAudit'] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _meterEntries = (d['entries'] as List<dynamic>? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _setRealMeter() async {
    final ctrl = TextEditingController(
      text: '${_meterAudit?['currentRealMeter'] ?? widget.vehicle.currentHours}',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('⏱️ असली मीटर रीडिंग सेट करें', style: TextStyle(fontWeight: FontWeight.w900)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          decoration: const InputDecoration(labelText: 'मशीन की असली रीडिंग (जैसे: 5671.7)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('सेव करें ✓')),
        ],
      ),
    );
    if (ok == true) {
      final val = double.tryParse(ctrl.text.trim());
      if (val == null || val < 0) return;
      await ApiClient.patch('/vehicles/${widget.vehicle.id}/meter', body: {'hoursReading': val});
      await _loadMeterLog();
      if (mounted) {
        await context.read<AppDataProvider>().loadVehicles();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('असली मीटर $val hrs अपडेट हो गया ✅'), backgroundColor: AppColors.success),
        );
      }
    }
  }

  Future<void> _loadBookings() async {
    try {
      final res = await ApiClient.get('/vehicles/${widget.vehicle.id}/bookings');
      if (mounted) setState(() => _bookings = res['data'] as List<dynamic>? ?? []);
    } catch (_) {}
  }

  Future<void> _addBooking() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    final dateStr = DateFormat('yyyy-MM-dd').format(picked);
    final partyCtrl = TextEditingController();
    final mobCtrl = TextEditingController();
    final siteCtrl = TextEditingController();
    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('एडवांस बुकिंग: $dateStr'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: partyCtrl, decoration: const InputDecoration(labelText: 'ग्राहक / पार्टी नाम *')),
            const SizedBox(height: 10),
            TextField(controller: mobCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'मोबाइल नंबर')),
            const SizedBox(height: 10),
            TextField(controller: siteCtrl, decoration: const InputDecoration(labelText: 'गांव / साइट स्थान')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('बुक करें')),
        ],
      ),
    );
    if (ok == true && partyCtrl.text.trim().isNotEmpty) {
      try {
        await ApiClient.post('/vehicles/${widget.vehicle.id}/bookings', body: {
          'date': dateStr,
          'partyName': partyCtrl.text.trim(),
          if (mobCtrl.text.trim().isNotEmpty) 'mobile': mobCtrl.text.trim(),
          if (siteCtrl.text.trim().isNotEmpty) 'siteLocation': siteCtrl.text.trim(),
        });
        await _loadBookings();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$dateStr की बुकिंग सेव हो गई!'), backgroundColor: AppColors.success),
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

  Future<void> _deleteBooking(String bookingId) async {
    await ApiClient.delete('/vehicles/${widget.vehicle.id}/bookings/$bookingId');
    await _loadBookings();
  }

  Future<void> _loadMonthlyUsage() async {
    setState(() => _loadingUsage = true);
    try {
      final month = DateFormat('yyyy-MM').format(DateTime.now());
      final res = await ApiClient.get('/vehicles/${widget.vehicle.id}/monthly-usage', query: {'month': month});
      _monthlyUsage = res['data'] as Map<String, dynamic>?;
    } catch (_) {}
    if (mounted) setState(() => _loadingUsage = false);
  }

  Future<void> _addReading() async {
    String readingType = 'opening';
    final hoursCtrl = TextEditingController(text: widget.vehicle.currentHours.toString());
    final kmCtrl = TextEditingController(text: widget.vehicle.currentKm.toString());
    final dateCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('रीडिंग दर्ज करें (Hour / KM Meter)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: readingType,
                  decoration: const InputDecoration(labelText: 'रीडिंग प्रकार'),
                  items: const [
                    DropdownMenuItem(value: 'opening', child: Text('Opening (महीने की शुरुआती)')),
                    DropdownMenuItem(value: 'closing', child: Text('Closing (महीने की अंतिम)')),
                    DropdownMenuItem(value: 'daily', child: Text('Daily (दैनिक रीडिंग)')),
                  ],
                  onChanged: (v) => setD(() => readingType = v ?? 'opening'),
                ),
                const SizedBox(height: 10),
                TextField(controller: dateCtrl, decoration: const InputDecoration(labelText: 'तारीख (YYYY-MM-DD)')),
                const SizedBox(height: 10),
                TextField(
                  controller: hoursCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Hour Meter रीडिंग (घंटे)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: kmCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'KM रीडिंग (वैकल्पिक)'),
                ),
                const SizedBox(height: 10),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'नोट्स (वैकल्पिक)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('सेव'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      try {
        await ApiClient.post('/vehicles/${widget.vehicle.id}/readings', body: {
          'date': dateCtrl.text.trim(),
          'readingType': readingType,
          'hoursReading': double.tryParse(hoursCtrl.text),
          'kmReading': double.tryParse(kmCtrl.text),
          'notes': notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        });
        await _loadMonthlyUsage();
        await context.read<AppDataProvider>().loadVehicles();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('रीडिंग सेव हो गई!'), backgroundColor: AppColors.success),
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
    final data = context.watch<AppDataProvider>();
    final matchedVehs = data.vehicles.where((v) => v.id == widget.vehicle.id);
    final vehicle = matchedVehs.isNotEmpty ? matchedVehs.first : widget.vehicle;
    final workHistory = data.rentEntries.where((r) => r.vehicleId == vehicle.id).toList();
    final expenseHistory = data.expenses.where((e) => e.vehicleId == vehicle.id).toList();

    final totalWorkRev = workHistory.fold<double>(0, (s, r) => s + r.totalAmount);
    final totalExpAmt = expenseHistory.fold<double>(0, (s, e) => s + e.amount);

    final realRun = (_meterAudit?['realMeterRunHours'] as num?)?.toDouble() ?? 0;
    final meterDayWork = (_meterAudit?['meterDaysBilledWorkHours'] as num?)?.toDouble() ?? 0;
    final allBilledWork = (_meterAudit?['billedWorkHours'] as num?)?.toDouble() ?? 0;
    final extraHrs = (_meterAudit?['extraRoadHours'] as num?)?.toDouble() ?? 0;
    final totalRev = (_meterAudit?['totalRevenue'] as num?)?.round() ?? totalWorkRev.round();
    final revPerWorkHr = (_meterAudit?['revenuePerWorkHour'] as num?)?.round() ?? 0;
    final burnRate = (_fuelAudit?['burnRatePerHour'] as num?)?.toDouble() ?? 4.5;
    final hrsUntilFuel = _fuelAudit?['hoursUntilNextFuel'];
    final fuelLeft = _fuelAudit?['estimatedFuelLeft'];
    final needsFuelSoon = _fuelAudit?['needsFuelSoon'] == true;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(vehicle.name),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => VehicleFormScreen(vehicle: vehicle)),
              ),
            ),
            IconButton(
              tooltip: 'Delete (Backup)',
              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
              onPressed: () async {
                final deleted = await deleteWithBackup(
                  context,
                  apiPath: '/vehicles/${vehicle.id}',
                  entityType: 'vehicle',
                  originalId: vehicle.id,
                  label: vehicle.name,
                  onSuccess: () => context.read<AppDataProvider>().loadVehicles(),
                );
                if (deleted && mounted) Navigator.pop(context);
              },
            ),
          ],
          bottom: const TabBar(
            isScrollable: false,
            labelColor: AppColors.darkNavy,
            unselectedLabelColor: Colors.black54,
            indicatorColor: AppColors.darkNavy,
            indicatorWeight: 3,
            labelPadding: EdgeInsets.symmetric(horizontal: 2),
            labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
            unselectedLabelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: [
              Tab(text: '📊 समरी'),
              Tab(text: '📅 मीटर'),
              Tab(text: '🧾 काम'),
              Tab(text: '💸 खर्च/सेवा'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // TAB 1: Clean 1-Screen Executive Summary (Zero Clutter!)
            RefreshIndicator(
              onRefresh: () async {
                await Future.wait([_loadMeterLog(), _loadMonthlyUsage(), _loadBookings()]);
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 80),
                children: [
                  // Compact Vehicle Header + Current Meter Card
                  AppCard(
                    color: AppColors.primaryLight,
                    borderColor: AppColors.primaryDark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    vehicle.registrationNo,
                                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${vehicle.type.toUpperCase()} • ₹${vehicle.defaultHourlyRate.toStringAsFixed(0)}/hr | ₹${vehicle.defaultTripRate.toStringAsFixed(0)}/trip',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.darkNavy,
                                foregroundColor: AppColors.primary,
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              onPressed: _setRealMeter,
                              child: const Text('मीटर सेट करें', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('⏱️ वर्तमान असली मीटर',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                              Text(
                                '${_meterAudit?['currentRealMeter'] ?? vehicle.currentHours} hrs',
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2x2 Clean Executive KPI Grid
                  Row(
                    children: [
                      Expanded(
                        child: _summaryTile(
                          icon: '⏱️',
                          title: 'मीटर बनाम काम',
                          bigValue: realRun > 0 ? '${realRun.toStringAsFixed(1)} घं' : '${allBilledWork.toStringAsFixed(1)} घं',
                          subtitle: realRun > 0
                              ? 'काम: ${meterDayWork.toStringAsFixed(1)}h • रोड: ${extraHrs.toStringAsFixed(1)}h'
                              : 'कुल बिल काम (मीटर फोटो लें)',
                          accent: AppColors.darkNavy,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _summaryTile(
                          icon: '💰',
                          title: 'कुल कमाई',
                          bigValue: '₹$totalRev',
                          subtitle: revPerWorkHr > 0 ? 'औसत ₹$revPerWorkHr / घं' : 'कुल काम: ${allBilledWork.toStringAsFixed(1)}h',
                          accent: AppColors.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _summaryTile(
                          icon: '⛽',
                          title: 'डीज़ल अलर्ट',
                          bigValue: hrsUntilFuel != null ? '~$hrsUntilFuel घं' : '${burnRate.toStringAsFixed(1)} L/h',
                          subtitle: hrsUntilFuel != null
                              ? (needsFuelSoon ? '🔴 तुरंत भरवाएं (~$fuelLeft L)' : 'बचा ~$fuelLeft L • ${burnRate.toStringAsFixed(1)} L/h')
                              : 'डीज़ल एंट्री डालें',
                          accent: needsFuelSoon ? AppColors.danger : AppColors.warning,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _summaryTile(
                          icon: '🔧',
                          title: 'अगली सर्विस',
                          bigValue: vehicle.engineOilStatus.isDue
                              ? 'ऑयल DUE!'
                              : '${vehicle.engineOilStatus.hoursRemaining.toStringAsFixed(0)}h बाकी',
                          subtitle: 'ट्रांसमिशन: ${vehicle.transmissionStatus.hoursRemaining.toStringAsFixed(0)}h बाकी',
                          accent: (vehicle.engineOilStatus.isDue || vehicle.transmissionStatus.isDue)
                              ? AppColors.danger
                              : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Compact Service Schedule Card (Replaces duplicate old cards!)
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('🔧 सर्विस शेड्यूल',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                            TextButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => ServiceFormScreen(vehicle: vehicle)),
                              ),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('नई सर्विस', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                        const Divider(height: 12),
                        _serviceRow(
                          'इंजन ऑयल (हर ${vehicle.engineOilIntervalHours.round()}h)',
                          'अगली: ${vehicle.engineOilStatus.nextDueAtHours.toStringAsFixed(0)}h',
                          vehicle.engineOilStatus.isDue,
                          vehicle.engineOilStatus.hoursRemaining,
                        ),
                        const SizedBox(height: 8),
                        _serviceRow(
                          'ट्रांसमिशन (हर ${vehicle.transmissionIntervalHours.round()}h)',
                          'अगली: ${vehicle.transmissionStatus.nextDueAtHours.toStringAsFixed(0)}h',
                          vehicle.transmissionStatus.isDue,
                          vehicle.transmissionStatus.hoursRemaining,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Quick Action Buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                          icon: const Icon(Icons.speed, size: 18),
                          label: const Text('रीडिंग जोड़ें', style: TextStyle(fontWeight: FontWeight.w800)),
                          onPressed: _addReading,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.darkNavy,
                            minimumSize: const Size(0, 44),
                          ),
                          icon: const Icon(Icons.event_available, size: 18),
                          label: const Text('एडवांस बुकिंग', style: TextStyle(fontWeight: FontWeight.w900)),
                          onPressed: _addBooking,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // TAB 2: Full-Screen Meter & Photo Audit Tables
            RefreshIndicator(
              onRefresh: _loadMeterLog,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
                children: [
                  const Text('📅 दिन-वार मीटर, काम, डीज़ल व कमाई टेबल',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppColors.darkNavy)),
                  const SizedBox(height: 6),
                  if (_dailyAudit.isEmpty)
                    const AppCard(child: Padding(padding: EdgeInsets.all(16), child: Text('अभी तक कोई दैनिक मीटर डेटा नहीं है।')))
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.darkNavy, width: 1),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(AppColors.darkNavy),
                            headingRowHeight: 36,
                            dataRowMinHeight: 36,
                            dataRowMaxHeight: 44,
                            columnSpacing: 10,
                            horizontalMargin: 8,
                            columns: const [
                              DataColumn(label: Text('तिथि', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(label: Text('मीटर', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(numeric: true, label: Text('असली', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(numeric: true, label: Text('रोड', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(numeric: true, label: Text('डीज़ल', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(numeric: true, label: Text('कमाई', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                            ],
                            rows: [
                              ..._dailyAudit.take(25).map((r) {
                                final openM = r['openingMeter'];
                                final closeM = r['closingMeter'];
                                final mStr = (openM != null && closeM != null)
                                    ? '$openM→$closeM'
                                    : (openM != null ? '$openM' : '-');
                                final fuelL = (r['fuelLitres'] as num?)?.toDouble() ?? 0;
                                return DataRow(
                                  cells: [
                                    DataCell(Text(r['date']?.toString() ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                                    DataCell(Text(mStr, style: const TextStyle(fontSize: 11))),
                                    DataCell(Text('${r['realRunHours']}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                                    DataCell(Text('${r['billedWorkHours']}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.success))),
                                    DataCell(Text('${r['extraHours']}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.danger))),
                                    DataCell(Text(fuelL > 0 ? '${fuelL.toStringAsFixed(0)}L' : '-', style: const TextStyle(fontSize: 11))),
                                    DataCell(Text('₹${r['revenue']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.darkNavy))),
                                  ],
                                );
                              }),
                              DataRow(
                                color: WidgetStateProperty.all(AppColors.primaryLight),
                                cells: [
                                  const DataCell(Text('कुल योग', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
                                  const DataCell(Text('-')),
                                  DataCell(Text('${realRun.toStringAsFixed(1)}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataCell(Text('${allBilledWork.toStringAsFixed(1)}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.success))),
                                  DataCell(Text('${extraHrs.toStringAsFixed(1)}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.danger))),
                                  DataCell(Text('${_fuelAudit?['totalFuelLitres'] ?? 0}L', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataCell(Text('₹$totalRev', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.darkNavy))),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text('📸 मीटर फोटो व रीडिंग इतिहास (${_meterEntries.length})',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                  const SizedBox(height: 6),
                  if (_meterEntries.isEmpty)
                    const AppCard(child: Padding(padding: EdgeInsets.all(16), child: Text('कोई मीटर फोटो अपलोड नहीं है।')))
                  else
                    ..._meterEntries.take(20).map((m) {
                      final photo = m['photoUrl']?.toString() ?? '';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppCard(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${m['date'] ?? '-'} • ${m['readingHours'] != null ? '${m['readingHours']} hrs' : '-'}',
                                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${m['source'] ?? ''} • ${m['driverName'] ?? ''}${m['notes'] != null ? ' • ${m['notes']}' : ''}',
                                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              if (photo.isNotEmpty)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 34),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                  ),
                                  icon: const Icon(Icons.photo_camera, size: 16, color: AppColors.darkNavy),
                                  label: const Text('फोटो', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                  onPressed: () => showFullPhotoDialog(
                                    context,
                                    photo,
                                    title: '${m['date']} • ${m['readingHours'] ?? '-'} hrs',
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

            // TAB 3: Work History (काम इतिहास)
            ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 80),
              children: [
                AppCard(
                  color: AppColors.successLight,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('कुल काम (${workHistory.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                      Text('₹${totalWorkRev.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.success)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (workHistory.isEmpty)
                  const AppCard(child: Text('इस गाड़ी का कोई काम इतिहास नहीं है।'))
                else
                  ...workHistory.map((r) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppCard(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(r.partyName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                                    Text('${r.date} • ${r.quantity} ${r.billingMode.replaceAll('_', ' ')}',
                                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  ],
                                ),
                              ),
                              Text('₹${r.totalAmount.toStringAsFixed(0)}',
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.success)),
                            ],
                          ),
                        ),
                      )),
              ],
            ),

            // TAB 4: Expenses, Documents & Bookings (खर्च, दस्तावेज़ व बुकिंग)
            ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 80),
              children: [
                AppCard(
                  color: AppColors.dangerLight,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('इस गाड़ी का कुल खर्च (${expenseHistory.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                      Text('₹${totalExpAmt.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.danger)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (expenseHistory.isEmpty)
                  const AppCard(child: Text('इस गाड़ी का कोई खर्च दर्ज नहीं है।'))
                else
                  ...expenseHistory.take(15).map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppCard(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(e.categoryNameHi ?? e.categoryKey,
                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                                    Text('${e.date} • ${e.paymentMode.toUpperCase()}',
                                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                  ],
                                ),
                              ),
                              Text('₹${e.amount.toStringAsFixed(0)}',
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.danger)),
                            ],
                          ),
                        ),
                      )),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('📄 वाहन दस्तावेज़', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                      const SizedBox(height: 8),
                      Text('Insurance Expiry: ${vehicle.insuranceExpiry ?? "-"}'),
                      Text('Fitness Expiry: ${vehicle.fitnessExpiry ?? "-"}'),
                      Text('Permit Expiry: ${vehicle.permitExpiry ?? "-"}'),
                      Text('PUC Expiry: ${vehicle.pucExpiry ?? "-"}'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('📅 एडवांस बुकिंग (${_bookings.length})',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.darkNavy)),
                    TextButton.icon(
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('नई बुकिंग', style: TextStyle(fontWeight: FontWeight.w900)),
                      onPressed: _addBooking,
                    ),
                  ],
                ),
                if (_bookings.isEmpty)
                  const AppCard(
                    child: Text('इस गाड़ी की कोई आने वाली बुकिंग नहीं है।',
                        style: TextStyle(color: AppColors.textSecondary)),
                  )
                else
                  ..._bookings.map((raw) {
                    final b = Map<String, dynamic>.from(raw as Map);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: AppColors.primaryLight,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                b['date']?.toString() ?? '-',
                                style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.darkNavy, fontSize: 12),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(b['partyName']?.toString() ?? '-',
                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                  Text(
                                    '${b['siteLocation'] ?? ''}${b['mobile'] != null ? ' • ${b['mobile']}' : ''}'.trim(),
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cancel booking',
                              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                              onPressed: () => _deleteBooking(b['id'].toString()),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryTile({
    required String icon,
    required String title,
    required String bigValue,
    required String subtitle,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$icon $title',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(bigValue, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: accent)),
          ),
          const SizedBox(height: 4),
          Text(subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  Widget _serviceRow(String title, String nextText, bool isDue, double remaining) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
              Text(nextText, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
        ),
        isDue
            ? StatusBadge.danger('ओवरड्यू (${remaining.abs().toStringAsFixed(0)}h)')
            : StatusBadge.success('${remaining.toStringAsFixed(0)}h बाकी'),
      ],
    );
  }
}
