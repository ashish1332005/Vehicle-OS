import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/fuel_slip_ocr_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/photo_viewer_dialog.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/voice_search_field.dart';
import 'admin_bill_preview_screen.dart';

/// Exact Paper-Register Style Supplier / Petrol Pump Ledger (खाताबही LEDGER):
/// तिथि | विवरण (ड्राइवर • गाड़ी / सामान) | नामे (Debit) | जमा (Credit) | शेष (Balance) | 📷 / 🗑️
class SupplierDetailScreen extends StatefulWidget {
  final String supplierId;
  final String? initialName;

  const SupplierDetailScreen({
    super.key,
    required this.supplierId,
    this.initialName,
  });

  @override
  State<SupplierDetailScreen> createState() => _SupplierDetailScreenState();
}

class _SupplierDetailScreenState extends State<SupplierDetailScreen> {
  Map<String, dynamic>? _supplier;
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _timeline = [];
  List<Map<String, dynamic>> _pendingBills = [];
  bool _loading = true;

  String? _from;
  String? _to;
  String? _vehicleId;

  static const _supplierTypes = [
    ('diesel_pump', '⛽ डीज़ल पंप'),
    ('spare_parts', '🔧 स्पेयर पार्ट्स'),
    ('tyre', '🛞 टायर दुकान'),
    ('mechanic', '🛠️ मिस्त्री / सर्विस'),
    ('oil_grease', '🛢️ ऑयल / ग्रीस'),
    ('other', '📦 अन्य'),
  ];

  @override
  void initState() {
    super.initState();
    _loadLedger();
  }

  Future<void> _loadLedger() async {
    setState(() => _loading = true);
    try {
      final query = <String, String>{};
      if (_from != null && _from!.isNotEmpty) query['from'] = _from!;
      if (_to != null && _to!.isNotEmpty) query['to'] = _to!;
      if (_vehicleId != null && _vehicleId!.isNotEmpty) query['vehicleId'] = _vehicleId!;

      final res = await ApiClient.get('/suppliers/${widget.supplierId}/ledger', query: query);
      _supplier = res['supplier'] is Map ? Map<String, dynamic>.from(res['supplier'] as Map) : null;
      _summary = res['summary'] is Map ? Map<String, dynamic>.from(res['summary'] as Map) : {};
      _timeline = (res['timeline'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _pendingBills = (res['pendingBills'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  String _fmt(dynamic v) => NumberFormat.decimalPattern('en_IN').format(((v as num?)?.toDouble() ?? 0).round());

  String _resolvePhotoUrl(String raw) {
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return '${ApiConfig.baseUrl}$raw';
  }

  void _showBillPhoto(String rawUrl) {
    showFullPhotoDialog(context, rawUrl, title: 'बिल / पर्ची फोटो');
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: now.add(const Duration(days: 30)),
      initialDateRange: _from != null && _to != null
          ? DateTimeRange(start: DateTime.parse(_from!), end: DateTime.parse(_to!))
          : DateTimeRange(start: DateTime(now.year, now.month, 1), end: now),
    );
    if (picked != null) {
      setState(() {
        _from = DateFormat('yyyy-MM-dd').format(picked.start);
        _to = DateFormat('yyyy-MM-dd').format(picked.end);
      });
      await _loadLedger();
    }
  }

  Future<void> _addPurchaseDialog() async {
    final suppliers = context.read<AppDataProvider>().suppliers;
    final supList = suppliers.isNotEmpty
        ? suppliers
        : [if (_supplier != null) _supplier!];
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminBillPreviewScreen(
          suppliers: supList,
          initialSupplierId: widget.supplierId,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _loadLedger();
      await Future.wait([
        context.read<AppDataProvider>().loadSuppliers(),
        context.read<AppDataProvider>().loadExpenses(),
        context.read<AppDataProvider>().loadDashboard(),
      ]);
    }
  }

  Future<void> _quickMarkPaidDialog(Map<String, dynamic> row) async {
    final rawId = row['rawId']?.toString() ?? '';
    if (rawId.isEmpty) return;
    final total = ((row['debit'] as num?)?.toDouble() ?? 0);
    final alreadyPaid = ((row['paidNowAmount'] as num?)?.toDouble() ?? 0);
    final remaining = (total - alreadyPaid).clamp(0, total);
    final amtCtrl = TextEditingController(text: (remaining > 0 ? remaining : total).round().toString());
    String payMode = 'upi';
    String paidDate = DateFormat('yyyy-MM-dd').format(DateTime.now());

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('✅ बिल भुगतान दर्ज करें', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(row['particulars']?.toString() ?? '-',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () async {
                    final initDt = DateTime.tryParse(paidDate) ?? DateTime.now();
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: initDt.isAfter(DateTime.now()) ? DateTime.now() : initDt,
                      firstDate: DateTime(2022),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) setD(() => paidDate = DateFormat('yyyy-MM-dd').format(picked));
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: '📅 भुगतान तारीख',
                      prefixIcon: Icon(Icons.calendar_today, size: 16),
                    ),
                    child: Text(paidDate, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'भुगतान राशि ₹ (पूरा या आंशिक) *',
                    helperText: 'कुल बिल: ₹${total.round()}${alreadyPaid > 0 ? ' • पहले दिया: ₹${alreadyPaid.round()}' : ''}',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: payMode,
                  decoration: const InputDecoration(labelText: 'भुगतान माध्यम'),
                  items: const [
                    DropdownMenuItem(value: 'upi', child: Text('📱 UPI / PhonePe')),
                    DropdownMenuItem(value: 'cash', child: Text('💵 नकद (Cash)')),
                    DropdownMenuItem(value: 'bank', child: Text('🏦 बैंक (Bank)')),
                  ],
                  onChanged: (v) => setD(() => payMode = v ?? 'upi'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('भुगतान सेव करें ✓', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final payAmt = double.tryParse(amtCtrl.text.trim()) ?? 0;
      if (payAmt <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सही भुगतान राशि (₹) दर्ज करें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        await ApiClient.put('/credit-parts/$rawId', body: {
          'markPaidNow': true,
          'paidNowAmount': payAmt,
          'paidDate': paidDate,
          'paymentMode': payMode,
        });
        await _loadLedger();
        if (mounted) {
          await Future.wait([
            context.read<AppDataProvider>().loadSuppliers(),
            context.read<AppDataProvider>().loadDashboard(),
          ]);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('₹${payAmt.round()} भुगतान दर्ज हो गया ✅'), backgroundColor: AppColors.success),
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

  Future<void> _showBillDetailSheet(Map<String, dynamic> row) async {
    final lineItems = (row['lineItems'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final photoUrl = row['billPhotoUrl']?.toString();
    final billDate = row['date']?.toString() ?? '-';
    final entryDate = row['entryDate']?.toString();
    final isPaid = row['isCashPurchase'] == true;
    final debit = ((row['debit'] as num?)?.toDouble() ?? 0);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text('🧾 बिल विवरण — ${_supplier?['name'] ?? ''}',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.darkNavy)),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                Text(
                  '📅 असली बिल तारीख: $billDate${(entryDate != null && entryDate != billDate) ? '  •  🗓️ एंट्री: $entryDate' : ''}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary),
                ),
                if (row['billNo'] != null)
                  Text('बिल नं.: #${row['billNo']}  •  गाड़ी: ${row['vehicleName'] ?? '-'}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (lineItems.isNotEmpty)
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.darkNavy),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: const BoxDecoration(
                            color: AppColors.darkNavy,
                            borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
                          ),
                          child: const Row(
                            children: [
                              Expanded(flex: 4, child: Text('सामान', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              Expanded(flex: 2, child: Text('मात्रा', textAlign: TextAlign.center, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              Expanded(flex: 2, child: Text('रेट', textAlign: TextAlign.center, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              Expanded(flex: 2, child: Text('राशि', textAlign: TextAlign.right, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                            ],
                          ),
                        ),
                        ...lineItems.map((it) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border, width: 0.6))),
                              child: Row(
                                children: [
                                  Expanded(flex: 4, child: Text(it['name']?.toString() ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                                  Expanded(flex: 2, child: Text(it['qty']?.toString() ?? '-', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                                  Expanded(flex: 2, child: Text(it['rate'] != null ? '₹${it['rate']}' : '-', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                                  Expanded(flex: 2, child: Text(it['amount'] != null ? '₹${it['amount']}' : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                                ],
                              ),
                            )),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          color: AppColors.primaryLight,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('कुल राशि', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                              Text('₹${_fmt(debit)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  AppCard(
                    child: Text('${row['particulars'] ?? '-'}\nकुल राशि: ₹${_fmt(debit)}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (photoUrl != null && photoUrl.isNotEmpty) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.photo_camera_back, size: 18),
                          label: const Text('बिल फोटो'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showBillPhoto(photoUrl);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (!isPaid) ...[
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
                          icon: const Icon(Icons.check_circle_outline, size: 18),
                          label: const Text('पेड करें'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _quickMarkPaidDialog(row);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.darkNavy),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('एडिट करें'),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final saved = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AdminBillPreviewScreen(
                                suppliers: context.read<AppDataProvider>().suppliers,
                                initialSupplierId: widget.supplierId,
                                existingBill: {...row, 'supplierId': widget.supplierId},
                              ),
                            ),
                          );
                          if (saved == true && mounted) await _loadLedger();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _legacyUnusedAddPurchaseDialog() async {
    final data = context.read<AppDataProvider>();
    final isPump = _supplier?['type'] == 'diesel_pump';
    final itemCtrl = TextEditingController(text: isPump ? 'डीज़ल' : '');
    final amountCtrl = TextEditingController();
    final litresCtrl = TextEditingController();
    final billCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    String? vehId = data.vehicles.isNotEmpty ? data.vehicles.first.id : null;
    String? drvId;
    bool isCash = false;
    String payMode = 'cash';
    Uint8List? billPhotoBytes;
    String? billPhotoName;
    bool scanning = false;
    final picker = ImagePicker();

    Future<void> handlePick(ImageSource src, StateSetter setD) async {
      final x = await picker.pickImage(source: src, imageQuality: 75, maxWidth: 1400);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      setD(() {
        billPhotoBytes = bytes;
        billPhotoName = x.name.isNotEmpty ? x.name : 'bill.jpg';
        scanning = !kIsWeb;
      });
      if (kIsWeb) return;
      try {
        final ocr = await FuelSlipOcrService.scanSmart(File(x.path));
        setD(() {
          if (ocr.amount != null) amountCtrl.text = ocr.amount!.toStringAsFixed(0);
          if (ocr.litres != null) litresCtrl.text = ocr.litres!.toString();
          if (ocr.billNo?.isNotEmpty == true) billCtrl.text = ocr.billNo!;
          if (ocr.vehicleHint?.isNotEmpty == true) {
            final vh = ocr.vehicleHint!.toLowerCase();
            final m = data.vehicles.where((v) =>
                v.registrationNo.toLowerCase().contains(vh) || v.name.toLowerCase().contains(vh));
            if (m.isNotEmpty) vehId = m.first.id;
          }
          if (ocr.itemsSummary?.isNotEmpty == true) itemCtrl.text = ocr.itemsSummary!;
        });
      } catch (_) {
      } finally {
        setD(() => scanning = false);
      }
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('नई खरीदी — ${_supplier?['name'] ?? ''}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 📷 Camera / Gallery Bill Photo + Auto-OCR!
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt, size: 18),
                        label: const Text('📷 फोटो लें', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        onPressed: () => handlePick(ImageSource.camera, setD),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('🖼️ गैलरी', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        onPressed: () => handlePick(ImageSource.gallery, setD),
                      ),
                    ),
                  ],
                ),
                if (scanning) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 3)),
                if (billPhotoBytes != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(billPhotoBytes!, height: 90, width: double.infinity, fit: BoxFit.cover),
                  ),
                ],
                const SizedBox(height: 8),
                InkWell(
                  onTap: () async {
                    final initDt = DateTime.tryParse(dateStr) ?? DateTime.now();
                    final pickedDt = await showDatePicker(
                      context: ctx,
                      initialDate: initDt.isAfter(DateTime.now()) ? DateTime.now() : initDt,
                      firstDate: DateTime(2023),
                      lastDate: DateTime.now(),
                    );
                    if (pickedDt != null) setD(() => dateStr = DateFormat('yyyy-MM-dd').format(pickedDt));
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: '📅 बिल की तारीख', prefixIcon: Icon(Icons.calendar_today, size: 16)),
                    child: Text(dateStr, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  value: vehId,
                  decoration: const InputDecoration(labelText: 'गाड़ी / मशीन'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('-- सामान्य --')),
                    ...data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.registrationNo})'))),
                  ],
                  onChanged: (v) => setD(() => vehId = v),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  value: drvId,
                  decoration: const InputDecoration(labelText: 'ड्राइवर (वैकल्पिक)'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('-- कोई नहीं --')),
                    ...data.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))),
                  ],
                  onChanged: (v) => setD(() => drvId = v),
                ),
                const SizedBox(height: 8),
                TextField(controller: itemCtrl, decoration: const InputDecoration(labelText: 'विवरण / सामान *')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'राशि (₹) *'),
                      ),
                    ),
                    if (isPump) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: litresCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'लीटर (L)'),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: billCtrl, decoration: const InputDecoration(labelText: 'बिल नं. (optional)')),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('तुरंत नकद / UPI भुगतान किया?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  subtitle: Text(isCash ? 'खाते में जमा + कैशबुक से घटेगा' : 'उधार (पंप/दुकान खाते में जुड़ेगा)',
                      style: const TextStyle(fontSize: 11)),
                  value: isCash,
                  onChanged: (v) => setD(() => isCash = v),
                ),
                if (isCash)
                  DropdownButtonFormField<String>(
                    value: payMode,
                    decoration: const InputDecoration(labelText: 'भुगतान माध्यम'),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('नकद (Cash)')),
                      DropdownMenuItem(value: 'upi', child: Text('ऑनलाइन (UPI)')),
                      DropdownMenuItem(value: 'bank', child: Text('बैंक (Bank)')),
                    ],
                    onChanged: (v) => setD(() => payMode = v ?? 'cash'),
                  ),
                const SizedBox(height: 6),
                VoiceSearchField(
                  controller: notesCtrl,
                  language: 'hi',
                  hintText: 'बोलकर विवरण / नोट (Narration)...',
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('सेव करें'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      if (itemCtrl.text.trim().isEmpty || (double.tryParse(amountCtrl.text.trim()) ?? 0) <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सामान का नाम और सही राशि (₹) ज़रूर भरें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        String? uploadedPhotoUrl;
        if (billPhotoBytes != null) {
          final up = await ApiClient.uploadBytes(
            bytes: billPhotoBytes!,
            filename: billPhotoName ?? 'bill.jpg',
            entityType: 'credit_part',
            entityId: widget.supplierId,
            date: dateStr,
          );
          uploadedPhotoUrl = ((up['data'] as Map?)?['url'] ?? (up['data'] as Map?)?['fileUrl'])?.toString();
        }
        await ApiClient.post('/suppliers/${widget.supplierId}/purchase', body: {
          'date': dateStr,
          'vehicleId': vehId,
          'driverId': drvId,
          'itemDescription': itemCtrl.text.trim(),
          'billedAmount': double.parse(amountCtrl.text.trim()),
          if ((double.tryParse(litresCtrl.text.trim()) ?? 0) > 0) 'fuelLitres': double.parse(litresCtrl.text.trim()),
          if (billCtrl.text.trim().isNotEmpty) 'billNo': billCtrl.text.trim(),
          if (uploadedPhotoUrl != null) 'billPhotoUrl': uploadedPhotoUrl,
          'isCashPurchase': isCash,
          'paymentMode': payMode,
          if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
        });
        await _loadLedger();
        if (mounted) {
          await Future.wait([
            context.read<AppDataProvider>().loadSuppliers(),
            context.read<AppDataProvider>().loadDashboard(),
          ]);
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

  Future<void> _addPaymentDialog() async {
    final amountCtrl = TextEditingController();
    final paidByCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String mode = 'cash';
    String dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('भुगतान दर्ज करें — ${_supplier?['name'] ?? ''}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  decoration: const InputDecoration(labelText: 'भुगतान राशि (₹) *', prefixIcon: Icon(Icons.currency_rupee)),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: mode,
                  decoration: const InputDecoration(labelText: 'माध्यम'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('💵 नकद (Cash)')),
                    DropdownMenuItem(value: 'upi', child: Text('📱 ऑनलाइन (UPI)')),
                    DropdownMenuItem(value: 'bank', child: Text('🏦 बैंक ट्रांसफर')),
                  ],
                  onChanged: (v) => setD(() => mode = v ?? 'cash'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: paidByCtrl,
                  decoration: const InputDecoration(
                    labelText: 'किसने / किसके हाथ से दिया (जैसे: सुशीलजी)',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'UTR / रसीद नंबर (optional)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'नोट (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('भुगतान सेव करें'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && (double.tryParse(amountCtrl.text.trim()) ?? 0) > 0) {
      try {
        await ApiClient.post('/suppliers/${widget.supplierId}/payments', body: {
          'date': dateStr,
          'amount': double.parse(amountCtrl.text.trim()),
          'paymentMode': mode,
          if (paidByCtrl.text.trim().isNotEmpty) 'paidByName': paidByCtrl.text.trim(),
          if (refCtrl.text.trim().isNotEmpty) 'referenceNo': refCtrl.text.trim(),
          if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
        });
        await _loadLedger();
        if (mounted) {
          await Future.wait([
            context.read<AppDataProvider>().loadSuppliers(),
            context.read<AppDataProvider>().loadDashboard(),
          ]);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('भुगतान दर्ज हो गया और कैशबुक में अपडेट हो गया ✓'), backgroundColor: AppColors.success),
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

  Future<void> _reconcilePending(Map<String, dynamic> pb) async {
    final amountCtrl = TextEditingController();
    final billCtrl = TextEditingController(text: pb['billNo']?.toString() ?? '');
    bool isCash = false;
    String mode = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('बिल राशि दर्ज करें'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('सामान: ${pb['itemDescription'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'पक्का बिल अमाउंट (₹) *'),
              ),
              const SizedBox(height: 8),
              TextField(controller: billCtrl, decoration: const InputDecoration(labelText: 'बिल नं. (optional)')),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('अभी नकद / UPI भुगतान किया?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                value: isCash,
                onChanged: (v) => setD(() => isCash = v),
              ),
              if (isCash)
                DropdownButtonFormField<String>(
                  value: mode,
                  decoration: const InputDecoration(labelText: 'माध्यम'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  ],
                  onChanged: (v) => setD(() => mode = v ?? 'cash'),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('सेव करें')),
          ],
        ),
      ),
    );

    if (ok == true) {
      final parsedAmt = double.tryParse(amountCtrl.text.trim()) ?? 0;
      if (parsedAmt <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सही बिल राशि (₹) दर्ज करें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        await ApiClient.post('/credit-parts/${pb['id']}/reconcile', body: {
          'amount': parsedAmt,
          'billNo': billCtrl.text.trim().isEmpty ? null : billCtrl.text.trim(),
          'billedDate': DateFormat('yyyy-MM-dd').format(DateTime.now()),
          'isCashPurchase': isCash,
          'paymentMode': mode,
        });
        await _loadLedger();
        if (mounted) {
          await Future.wait([
            context.read<AppDataProvider>().loadCreditParts(),
            context.read<AppDataProvider>().loadSuppliers(),
            context.read<AppDataProvider>().loadDashboard(),
          ]);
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

  Future<void> _editSupplierDialog() async {
    final s = _supplier;
    if (s == null) return;
    final nameCtrl = TextEditingController(text: s['name']?.toString() ?? '');
    final ownerCtrl = TextEditingController(text: s['ownerName']?.toString() ?? '');
    final mobileCtrl = TextEditingController(text: s['mobile']?.toString() ?? '');
    final villageCtrl = TextEditingController(text: s['village']?.toString() ?? '');
    final openCtrl = TextEditingController(text: ((s['openingBalance'] as num?)?.toDouble() ?? 0).toStringAsFixed(0));
    String type = s['type']?.toString() ?? 'spare_parts';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('दुकान / पंप संपादित करें'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'नाम *')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _supplierTypes.any((t) => t.$1 == type) ? type : 'spare_parts',
                  decoration: const InputDecoration(labelText: 'प्रकार'),
                  items: _supplierTypes.map((t) => DropdownMenuItem(value: t.$1, child: Text(t.$2))).toList(),
                  onChanged: (v) => setD(() => type = v ?? 'spare_parts'),
                ),
                const SizedBox(height: 8),
                TextField(controller: ownerCtrl, decoration: const InputDecoration(labelText: 'मालिक का नाम')),
                const SizedBox(height: 8),
                TextField(controller: mobileCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'मोबाइल')),
                const SizedBox(height: 8),
                TextField(controller: villageCtrl, decoration: const InputDecoration(labelText: 'गाँव / शहर')),
                const SizedBox(height: 8),
                TextField(
                  controller: openCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'प्रारंभिक शेष (Opening ₹)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('अपडेट करें')),
          ],
        ),
      ),
    );

    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      try {
        await ApiClient.put('/suppliers/${widget.supplierId}', body: {
          'name': nameCtrl.text.trim(),
          'type': type,
          'ownerName': ownerCtrl.text.trim().isEmpty ? null : ownerCtrl.text.trim(),
          'mobile': mobileCtrl.text.trim().isEmpty ? null : mobileCtrl.text.trim(),
          'village': villageCtrl.text.trim().isEmpty ? null : villageCtrl.text.trim(),
          'openingBalance': double.tryParse(openCtrl.text.trim()) ?? 0,
        });
        await _loadLedger();
        if (mounted) await context.read<AppDataProvider>().loadSuppliers();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  Future<void> _openWhatsApp() async {
    try {
      final res = await ApiClient.get('/suppliers/${widget.supplierId}/whatsapp-statement');
      final url = res['whatsappUrl']?.toString();
      if (url != null && url.isNotEmpty) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _openPdf() async {
    final token = await StorageService.getToken();
    final params = <String, String>{
      'token': token ?? '',
      if (_from != null && _from!.isNotEmpty) 'from': _from!,
      if (_to != null && _to!.isNotEmpty) 'to': _to!,
      if (_vehicleId != null && _vehicleId!.isNotEmpty) 'vehicleId': _vehicleId!,
    };
    final uri = Uri.parse('${ApiConfig.apiRoot}/suppliers/${widget.supplierId}/statement-pdf')
        .replace(queryParameters: params);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final name = _supplier?['name']?.toString() ?? widget.initialName ?? 'खाताबही';
    final closing = ((_summary['closingBalance'] as num?)?.toDouble() ?? 0);
    final broughtForward = ((_summary['broughtForward'] as num?)?.toDouble() ?? 0);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.darkNavy,
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          if (_supplier?['lat'] != null && _supplier?['lng'] != null)
            IconButton(
              tooltip: 'पंप लोकेशन (मैप)',
              icon: const Icon(Icons.location_on, color: AppColors.danger),
              onPressed: () {
                final lat = _supplier!['lat'];
                final lng = _supplier!['lng'];
                launchUrl(
                  Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          IconButton(tooltip: 'संपादित करें', icon: const Icon(Icons.edit_outlined), onPressed: _editSupplierDialog),
          IconButton(
            tooltip: 'डिलीट (बैकअप)',
            icon: const Icon(Icons.delete_outline, color: AppColors.danger),
            onPressed: () async {
              final deleted = await deleteWithBackup(
                context,
                apiPath: '/suppliers/${widget.supplierId}',
                entityType: 'supplier',
                originalId: widget.supplierId,
                label: name,
                onSuccess: () => context.read<AppDataProvider>().loadSuppliers(),
              );
              if (deleted && mounted) Navigator.pop(context, true);
            },
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(message: 'खाताबही लोड हो रही है...')
          : RefreshIndicator(
              onRefresh: _loadLedger,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  // 4-Box Summary Strip
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 2.35,
                    children: [
                      _statCard('प्रारंभिक शेष (B/F)', '₹${_fmt(broughtForward)}', AppColors.darkNavy),
                      _statCard('कुल खरीदी (नामे)', '₹${_fmt(_summary['totalDebit'])}', AppColors.warning),
                      _statCard('कुल भुगतान (जमा)', '₹${_fmt(_summary['totalCredit'])}', AppColors.success),
                      _statCard(
                        'बाकी देना (Balance)',
                        '₹${_fmt(closing)}',
                        closing > 0 ? AppColors.danger : AppColors.success,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 4 Action Buttons
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.darkNavy,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                          icon: const Icon(Icons.add_shopping_cart, size: 18),
                          label: const Text('+ खरीदी', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                          onPressed: _addPurchaseDialog,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                          icon: const Icon(Icons.payments_outlined, size: 18),
                          label: const Text('₹ भुगतान', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                          onPressed: _addPaymentDialog,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.share, size: 18, color: AppColors.success),
                          label: const Text('WhatsApp खाता', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          onPressed: _openWhatsApp,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.picture_as_pdf, size: 18, color: AppColors.danger),
                          label: const Text('PDF खाताबही', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          onPressed: _openPdf,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Filter Bar (Date Range + Vehicle)
                  AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                            icon: const Icon(Icons.date_range, size: 17),
                            label: Text(
                              _from != null && _to != null ? '$_from → $_to' : 'तारीख फ़िल्टर',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: _pickDateRange,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: (_vehicleId != null && data.vehicles.any((v) => v.id == _vehicleId)) ? _vehicleId : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: [
                              const DropdownMenuItem(value: null, child: Text('सभी गाड़ी', style: TextStyle(fontSize: 12))),
                              ...data.vehicles.map((v) => DropdownMenuItem(
                                    value: v.id,
                                    child: Text(v.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) {
                              setState(() => _vehicleId = v);
                              _loadLedger();
                            },
                          ),
                        ),
                        if (_from != null || _vehicleId != null)
                          IconButton(
                            tooltip: 'फ़िल्टर हटाएं',
                            icon: const Icon(Icons.clear, color: AppColors.danger, size: 20),
                            onPressed: () {
                              setState(() {
                                _from = null;
                                _to = null;
                                _vehicleId = null;
                              });
                              _loadLedger();
                            },
                          ),
                      ],
                    ),
                  ),

                  // Pending Bills Alert Strip
                  if (_pendingBills.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    AppCard(
                      color: AppColors.warningLight,
                      borderColor: AppColors.warning,
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('⏳ ${_pendingBills.length} बिल की राशि डालना बाकी है:',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                          const SizedBox(height: 6),
                          ..._pendingBills.map((pb) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${pb['date']} • ${pb['itemDescription']} (${pb['vehicleName'] ?? '-'})',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => _reconcilePending(pb),
                                      child: const Text('बिल जोड़ें', style: TextStyle(fontWeight: FontWeight.w900)),
                                    ),
                                  ],
                                ),
                              )),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),
                  const Text('खाताबही रजिस्टर (तिथि | विवरण | नामे | जमा | शेष)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                  const SizedBox(height: 6),

                  // Exact Paper-Register DataTable
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(AppColors.darkNavy),
                        headingTextStyle: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                        columnSpacing: 14,
                        horizontalMargin: 10,
                        columns: const [
                          DataColumn(label: Text('बिल तारीख')),
                          DataColumn(label: Text('विवरण (टैप पर आइटम)')),
                          DataColumn(label: Text('स्थिति')),
                          DataColumn(label: Text('खरीदी (₹)'), numeric: true),
                          DataColumn(label: Text('भुगतान (₹)'), numeric: true),
                          DataColumn(label: Text('शेष (₹)'), numeric: true),
                          DataColumn(label: Text('क्रिया')),
                        ],
                        rows: [
                          if (broughtForward != 0)
                            DataRow(
                              color: WidgetStateProperty.all(AppColors.primaryLight),
                              cells: [
                                DataCell(Text(_from ?? 'Opening', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                                const DataCell(Text('प्रारंभिक शेष (B/F)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                                const DataCell(Text('-')),
                                const DataCell(Text('-')),
                                const DataCell(Text('-')),
                                DataCell(Text('₹${_fmt(broughtForward)}',
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                                const DataCell(Text('')),
                              ],
                            ),
                          ..._timeline.map((row) {
                            final isPay = row['entryType'] == 'payment';
                            final debit = ((row['debit'] as num?)?.toDouble() ?? 0);
                            final credit = ((row['credit'] as num?)?.toDouble() ?? 0);
                            final bal = ((row['runningBalance'] as num?)?.toDouble() ?? 0);
                            final photoUrl = row['billPhotoUrl']?.toString();
                            final rawId = row['rawId']?.toString() ?? '';
                            final billDate = row['date']?.toString() ?? '-';
                            final entryDate = row['entryDate']?.toString();
                            final isPaid = row['isCashPurchase'] == true;
                            final paidNow = ((row['paidNowAmount'] as num?)?.toDouble() ?? 0);
                            final statusText = isPay
                                ? '💵 भुगतान'
                                : (isPaid
                                    ? '🟢 पेड'
                                    : (paidNow > 0 ? '🟡 आंशिक' : '🔴 उधार'));

                            return DataRow(
                              color: WidgetStateProperty.all(isPay ? AppColors.successLight.withValues(alpha: 0.45) : null),
                              cells: [
                                DataCell(
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(billDate, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                      if (!isPay && entryDate != null && entryDate.isNotEmpty && entryDate != billDate)
                                        Text('एंट्री: $entryDate',
                                            style: const TextStyle(fontSize: 9, color: AppColors.textSecondary)),
                                    ],
                                  ),
                                ),
                                DataCell(
                                  onTap: isPay ? null : () => _showBillDetailSheet(row),
                                  SizedBox(
                                    width: 170,
                                    child: Text(
                                      row['particulars']?.toString() ?? '-',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                DataCell(
                                  Text(statusText, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                ),
                                DataCell(
                                  Text(
                                    debit > 0 ? '₹${_fmt(debit)}' : '-',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: debit > 0 ? AppColors.danger : AppColors.textMuted,
                                    ),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    credit > 0 ? '₹${_fmt(credit)}' : '-',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: credit > 0 ? AppColors.success : AppColors.textMuted,
                                    ),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    '₹${_fmt(bal)}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                                  ),
                                ),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (photoUrl != null && photoUrl.isNotEmpty)
                                        IconButton(
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.only(right: 4),
                                          tooltip: 'फोटो देखें',
                                          icon: const Icon(Icons.photo_camera_back, size: 18, color: AppColors.darkNavy),
                                          onPressed: () => _showBillPhoto(photoUrl),
                                        ),
                                      if (!isPay && !isPaid && rawId.isNotEmpty)
                                        IconButton(
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.only(right: 4),
                                          tooltip: 'पेड मार्क करें',
                                          icon: const Icon(Icons.check_circle_outline, size: 18, color: AppColors.success),
                                          onPressed: () => _quickMarkPaidDialog(row),
                                        ),
                                      if (!isPay && rawId.isNotEmpty)
                                        IconButton(
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.only(right: 4),
                                          tooltip: 'बिल एडिट करें',
                                          icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.darkNavy),
                                          onPressed: () async {
                                            final saved = await Navigator.push<bool>(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => AdminBillPreviewScreen(
                                                  suppliers: context.read<AppDataProvider>().suppliers,
                                                  initialSupplierId: widget.supplierId,
                                                  existingBill: {...row, 'supplierId': widget.supplierId},
                                                ),
                                              ),
                                            );
                                            if (saved == true && mounted) await _loadLedger();
                                          },
                                        ),
                                      if (rawId.isNotEmpty)
                                        IconButton(
                                          constraints: const BoxConstraints(),
                                          padding: EdgeInsets.zero,
                                          tooltip: 'हटाएं',
                                          icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                                          onPressed: () => deleteWithBackup(
                                            context,
                                            apiPath: isPay
                                                ? '/suppliers/${widget.supplierId}/payments/$rawId'
                                                : '/credit-parts/$rawId',
                                            entityType: isPay ? 'supplier_payment' : 'credit_part',
                                            originalId: rawId,
                                            label: row['particulars']?.toString() ?? 'Entry',
                                            onSuccess: () async {
                                              await _loadLedger();
                                              if (mounted) await context.read<AppDataProvider>().loadSuppliers();
                                            },
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  if (_timeline.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: AppCard(child: Text('इस अवधि में कोई एंट्री नहीं मिली।')),
                    ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
          ),
        ],
      ),
    );
  }
}
