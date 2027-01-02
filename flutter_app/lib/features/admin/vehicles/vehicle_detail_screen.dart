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

    return DefaultTabController(
      length: 5,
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
            isScrollable: true,
            tabs: [
              Tab(text: 'जानकारी व रीडिंग'),
              Tab(text: 'काम इतिहास'),
              Tab(text: 'खर्च'),
              Tab(text: 'सर्विस व डॉक्यूमेंट'),
              Tab(text: 'बुकिंग'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(vehicle.registrationNo,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.darkNavy)),
                      const SizedBox(height: 8),
                      Text('प्रकार: ${vehicle.type.toUpperCase()} • ट्रैकिंग: ${vehicle.trackingMode}'),
                      Text('वर्तमान घंटे: ${vehicle.currentHours} hrs'),
                      Text('वर्तमान KM: ${vehicle.currentKm} km'),
                      Text('डिफ़ॉल्ट रेट: ₹${vehicle.defaultHourlyRate}/hr | ₹${vehicle.defaultTripRate}/trip'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Real Machine Meter Running vs Billed Working Audit + Meter Photo Log
                AppCard(
                  color: AppColors.primaryLight,
                  borderColor: AppColors.primaryDark,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text('⏱️ असली मीटर बनाम काम मिलान',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.darkNavy)),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.darkNavy,
                              foregroundColor: AppColors.primary,
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            onPressed: _setRealMeter,
                            child: const Text('मीटर सेट करें', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _auditBox(
                              'असली मीटर चला',
                              '${_meterAudit?['realMeterRunHours'] ?? 0} घं',
                              AppColors.darkNavy,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _auditBox(
                              'बिल हुआ काम',
                              '${_meterAudit?['billedWorkHours'] ?? 0} घं',
                              AppColors.success,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _auditBox(
                              'बिना काम / रोड',
                              '${_meterAudit?['extraRoadHours'] ?? 0} घं',
                              AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Revenue Efficiency Row
                      Row(
                        children: [
                          Expanded(
                            child: _auditBox(
                              'कुल कमाई',
                              '₹${_meterAudit?['totalRevenue'] ?? 0}',
                              AppColors.success,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _auditBox(
                              'कमाई / काम घं',
                              '₹${_meterAudit?['revenuePerWorkHour'] ?? 0}',
                              AppColors.darkNavy,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _auditBox(
                              'कमाई / मीटर घं',
                              '₹${_meterAudit?['revenuePerMeterHour'] ?? 0}',
                              AppColors.warning,
                            ),
                          ),
                        ],
                      ),
                      // Diesel Refill Countdown Banner ("कितने घंटे बाद डीज़ल की ज़रूरत है")
                      if (_fuelAudit != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _fuelAudit!['needsFuelSoon'] == true ? AppColors.dangerLight : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _fuelAudit!['needsFuelSoon'] == true ? AppColors.danger : AppColors.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.local_gas_station,
                                    size: 18,
                                    color: _fuelAudit!['needsFuelSoon'] == true ? AppColors.danger : AppColors.darkNavy,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      _fuelAudit!['hoursUntilNextFuel'] != null
                                          ? (_fuelAudit!['needsFuelSoon'] == true
                                              ? '🔴 डीज़ल तुरंत चाहिए! (~${_fuelAudit!['hoursUntilNextFuel']} घं बचा)'
                                              : '⛽ ~${_fuelAudit!['hoursUntilNextFuel']} घंटे बाद डीज़ल की ज़रूरत')
                                          : '⛽ डीज़ल औसत: ${_fuelAudit!['burnRatePerHour'] ?? 4.5} L/घंटा',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                        color: _fuelAudit!['needsFuelSoon'] == true ? AppColors.danger : AppColors.darkNavy,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'खपत: ${_fuelAudit!['burnRatePerHour'] ?? 4.5} L/घं${_fuelAudit!['lastFillLitres'] != null ? ' • आखिरी भरवाई: ${_fuelAudit!['lastFillLitres']} L (${_fuelAudit!['lastFillDate']}) • अनुमानित बचा: ${_fuelAudit!['estimatedFuelLeft'] ?? 0} L' : ''}',
                                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ],
                      // Service Due Countdown (Engine Oil + Transmission)
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('🔧 ऑटो सर्विस अलर्ट (मीटर आधारित)',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: AppColors.darkNavy)),
                            const SizedBox(height: 4),
                            Text(
                              '• इंजन ऑयल (${vehicle.engineOilIntervalHours.round()}h): ${vehicle.engineOilStatus.isDue ? '🔴 ओवरड्यू (${vehicle.engineOilStatus.hoursRemaining.abs().toStringAsFixed(1)}h)' : '${vehicle.engineOilStatus.hoursRemaining.toStringAsFixed(1)} घं बाकी (नियत: ${vehicle.engineOilStatus.nextDueAtHours.toStringAsFixed(0)}h)'}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: vehicle.engineOilStatus.isDue ? AppColors.danger : AppColors.darkNavy,
                              ),
                            ),
                            Text(
                              '• ट्रांसमिशन (${vehicle.transmissionIntervalHours.round()}h): ${vehicle.transmissionStatus.isDue ? '🔴 ओवरड्यू (${vehicle.transmissionStatus.hoursRemaining.abs().toStringAsFixed(1)}h)' : '${vehicle.transmissionStatus.hoursRemaining.toStringAsFixed(1)} घं बाकी (नियत: ${vehicle.transmissionStatus.nextDueAtHours.toStringAsFixed(0)}h)'}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: vehicle.transmissionStatus.isDue ? AppColors.danger : AppColors.darkNavy,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Day-by-Day Meter vs Work vs Revenue Table
                      if (_dailyAudit.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Text('📊 दिन-वार मीटर, काम व कमाई टेबल',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppColors.darkNavy)),
                        const SizedBox(height: 6),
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
                                headingRowHeight: 34,
                                dataRowMinHeight: 34,
                                dataRowMaxHeight: 42,
                                columnSpacing: 12,
                                horizontalMargin: 8,
                                columns: const [
                                  DataColumn(label: Text('तिथि', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(label: Text('मीटर', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(numeric: true, label: Text('असली', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(numeric: true, label: Text('बिना काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(numeric: true, label: Text('कमाई', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                ],
                                rows: _dailyAudit.take(15).map((r) {
                                  final openM = r['openingMeter'];
                                  final closeM = r['closingMeter'];
                                  final mStr = (openM != null && closeM != null)
                                      ? '$openM→$closeM'
                                      : (openM != null ? '$openM→अगला दिन' : '-');
                                  return DataRow(
                                    cells: [
                                      DataCell(Text(r['date']?.toString() ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                                      DataCell(Text(mStr, style: const TextStyle(fontSize: 11))),
                                      DataCell(Text('${r['realRunHours']}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                                      DataCell(Text('${r['billedWorkHours']}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.success))),
                                      DataCell(Text('${r['extraHours']}h', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.danger))),
                                      DataCell(Text('₹${r['revenue']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.darkNavy))),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (_meterEntries.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text('📸 मीटर फोटो व रीडिंग इतिहास (${_meterEntries.length})',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                          children: _meterEntries.take(20).map((m) {
                            final photo = m['photoUrl']?.toString() ?? '';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  if (photo.isNotEmpty)
                                    GestureDetector(
                                      onTap: () => showFullPhotoDialog(
                                        context,
                                        photo,
                                        title: '${m['date']} • ${m['readingHours'] ?? '-'} hrs',
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppColors.primaryDark),
                                        ),
                                        child: const Icon(Icons.photo_camera, size: 18, color: AppColors.darkNavy),
                                      ),
                                    )
                                  else
                                    const Icon(Icons.speed, size: 20, color: AppColors.textSecondary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${m['date']} • ${m['source']}',
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                        Text('${m['driverName'] ?? ''}${m['notes'] != null ? ' • ${m['notes']}' : ''}',
                                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    m['readingHours'] != null ? '${m['readingHours']} hrs' : 'फोटो देखें',
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Monthly Opening vs Closing Reading Card
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('मासिक मीटर रीडिंग', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 38)),
                            icon: const Icon(Icons.speed, size: 16),
                            label: const Text('रीडिंग जोड़ें', style: TextStyle(fontSize: 12)),
                            onPressed: _addReading,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_loadingUsage)
                        const LinearProgressIndicator()
                      else if (_monthlyUsage != null) ...[
                        Text(
                          'इस महीने चली: ${_monthlyUsage!['totalHoursRun'] ?? 0} hrs  •  ${_monthlyUsage!['totalKmRun'] ?? 0} km',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Opening: ${(_monthlyUsage!['openingReading'] as Map?)?['hoursReading'] ?? '-'} hrs  |  Closing: ${(_monthlyUsage!['closingReading'] as Map?)?['hoursReading'] ?? '-'} hrs',
                          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('सर्विस स्टेटस', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('इंजन ऑयल (हर ${vehicle.engineOilIntervalHours.toInt()} hrs)'),
                          vehicle.engineOilStatus.isDue
                              ? StatusBadge.danger('DUE')
                              : StatusBadge.success('${vehicle.engineOilStatus.hoursRemaining.toInt()} hrs बाकी'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('ट्रांसमिशन (हर ${vehicle.transmissionIntervalHours.toInt()} hrs)'),
                          vehicle.transmissionStatus.isDue
                              ? StatusBadge.danger('DUE')
                              : StatusBadge.success('${vehicle.transmissionStatus.hoursRemaining.toInt()} hrs बाकी'),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: workHistory.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = workHistory[i];
                return AppCard(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.partyName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${r.date} • ${r.quantity} ${r.billingMode.replaceAll('_', ' ')}'),
                        ],
                      ),
                      Text('₹${r.totalAmount.toStringAsFixed(0)}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success)),
                    ],
                  ),
                );
              },
            ),
            ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: expenseHistory.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final e = expenseHistory[i];
                return AppCard(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.categoryNameHi ?? e.categoryKey, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${e.date} • ${e.paymentMode.toUpperCase()}'),
                        ],
                      ),
                      Text('₹${e.amount.toStringAsFixed(0)}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.danger)),
                    ],
                  ),
                );
              },
            ),
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('वाहन दस्तावेज़', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 10),
                      Text('Insurance Expiry: ${vehicle.insuranceExpiry ?? "-"}'),
                      Text('Fitness Expiry: ${vehicle.fitnessExpiry ?? "-"}'),
                      Text('Permit Expiry: ${vehicle.permitExpiry ?? "-"}'),
                      Text('PUC Expiry: ${vehicle.pucExpiry ?? "-"}'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  icon: const Icon(Icons.build),
                  label: const Text('नई सर्विस रिकॉर्ड करें'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ServiceFormScreen(vehicle: vehicle)),
                  ),
                ),
              ],
            ),
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ElevatedButton.icon(
                  icon: const Icon(Icons.event_available),
                  label: const Text('नई एडवांस बुकिंग जोड़ें'),
                  onPressed: _addBooking,
                ),
                const SizedBox(height: 12),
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

  Widget _auditBox(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color)),
          ),
        ],
      ),
    );
  }
}
