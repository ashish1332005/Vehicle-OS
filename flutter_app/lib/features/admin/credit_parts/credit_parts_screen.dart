import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/fuel_slip_ocr_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/photo_viewer_dialog.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/widgets/voice_search_field.dart';
import '../../../models/credit_part_model.dart';
import 'admin_bill_preview_screen.dart';
import 'supplier_detail_screen.dart';

/// Complete 3-Tab Business Bahi-Khata (Supplier & Petrol Pump KhataBook):
/// Tab 1: खाते (पंप / दुकानें) — Supplier cards with Payable Due -> Tap for exact Paper Register
/// Tab 2: सभी खरीदी (All Purchases + ALL Filters: Date, Vehicle, Supplier, Category, Driver, Mode, Search)
/// Tab 3: बाकी बिल (Pending Bills to reconcile -> Udhaar or Cash/UPI)
class CreditPartsScreen extends StatefulWidget {
  const CreditPartsScreen({super.key});

  @override
  State<CreditPartsScreen> createState() => _CreditPartsScreenState();
}

class _CreditPartsScreenState extends State<CreditPartsScreen> {
  // Tab 1 state (Suppliers)
  List<Map<String, dynamic>> _suppliers = [];
  Map<String, dynamic> _supplierSummary = {};
  bool _loadingSuppliers = true;
  String _supplierTypeFilter = 'all';
  bool _dueOnly = false;
  final _supplierSearchCtrl = TextEditingController();

  // Tab 2 state (All Purchases + Filters)
  List<Map<String, dynamic>> _purchases = [];
  Map<String, dynamic> _purchaseSummary = {};
  bool _loadingPurchases = true;
  String? _pFrom;
  String? _pTo;
  String? _pVehicleId;
  String? _pSupplierId;
  String? _pCategoryKey;
  String? _pDriverId;
  String _pPaymentMode = 'all';
  String _pStatus = 'all';
  final _purchaseSearchCtrl = TextEditingController();

  static const _supplierTypes = [
    ('diesel_pump', '⛽ डीज़ल पंप'),
    ('spare_parts', '🔧 स्पेयर पार्ट्स'),
    ('tyre', '🛞 टायर दुकान'),
    ('mechanic', '🛠️ मिस्त्री / सर्विस'),
    ('oil_grease', '🛢️ ऑयल / ग्रीस'),
    ('other', '📦 अन्य'),
  ];

  static const _categories = [
    ('fuel', 'डीज़ल / पेट्रोल'),
    ('spare_parts', 'स्पेयर पार्ट्स'),
    ('tyre', 'टायर'),
    ('maintenance', 'सर्विस / मरम्मत'),
    ('oil', 'ऑयल / ग्रीस'),
    ('other', 'अन्य'),
  ];

  @override
  void initState() {
    super.initState();
    _loadAllTabs();
  }

  @override
  void dispose() {
    _supplierSearchCtrl.dispose();
    _purchaseSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAllTabs() async {
    await Future.wait([
      _loadSuppliers(),
      _loadPurchases(),
      context.read<AppDataProvider>().loadCreditParts().catchError((_) {}),
    ]);
  }

  Future<void> _loadSuppliers() async {
    setState(() => _loadingSuppliers = true);
    try {
      final q = <String, String>{};
      if (_supplierTypeFilter != 'all') q['type'] = _supplierTypeFilter;
      if (_dueOnly) q['dueOnly'] = 'true';
      if (_supplierSearchCtrl.text.trim().isNotEmpty) q['q'] = _supplierSearchCtrl.text.trim();
      final res = await ApiClient.get('/suppliers', query: q);
      _suppliers = (res['data'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _supplierSummary = res['summary'] is Map ? Map<String, dynamic>.from(res['summary'] as Map) : {};
    } catch (_) {}
    if (mounted) setState(() => _loadingSuppliers = false);
  }

  Future<void> _loadPurchases() async {
    setState(() => _loadingPurchases = true);
    try {
      final q = <String, String>{};
      if (_pFrom != null && _pFrom!.isNotEmpty) q['from'] = _pFrom!;
      if (_pTo != null && _pTo!.isNotEmpty) q['to'] = _pTo!;
      if (_pVehicleId != null && _pVehicleId!.isNotEmpty) q['vehicleId'] = _pVehicleId!;
      if (_pSupplierId != null && _pSupplierId!.isNotEmpty) q['supplierId'] = _pSupplierId!;
      if (_pCategoryKey != null && _pCategoryKey!.isNotEmpty) q['categoryKey'] = _pCategoryKey!;
      if (_pDriverId != null && _pDriverId!.isNotEmpty) q['driverId'] = _pDriverId!;
      if (_pPaymentMode != 'all') q['paymentMode'] = _pPaymentMode;
      if (_pStatus != 'all') q['status'] = _pStatus;
      if (_purchaseSearchCtrl.text.trim().isNotEmpty) q['q'] = _purchaseSearchCtrl.text.trim();

      final res = await ApiClient.get('/suppliers/purchases/all', query: q);
      _purchases = (res['data'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _purchaseSummary = res['summary'] is Map ? Map<String, dynamic>.from(res['summary'] as Map) : {};
    } catch (_) {}
    if (mounted) setState(() => _loadingPurchases = false);
  }

  String _fmt(dynamic v) => NumberFormat.decimalPattern('en_IN').format(((v as num?)?.toDouble() ?? 0).round());

  Future<void> _quickAdminPurchaseDialog() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminBillPreviewScreen(suppliers: _suppliers),
      ),
    );
    if (saved == true && mounted) {
      await _loadAllTabs();
    }
  }

  Future<void> _legacyUnusedQuickAdminPurchaseDialog() async {
    final data = context.read<AppDataProvider>();
    String supplierId = _suppliers.isNotEmpty ? _suppliers.first['id'].toString() : '__NEW__';
    final newShopCtrl = TextEditingController();
    String? vehId = data.vehicles.isNotEmpty ? data.vehicles.first.id : null;
    final itemCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final litresCtrl = TextEditingController();
    final rateCtrl = TextEditingController();
    final billNoCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool isCash = false;
    String payMode = 'cash';
    File? billPhoto;
    Uint8List? billPhotoBytes;
    String? billPhotoName;
    bool scanning = false;
    String? ocrStatusMsg;
    List<Map<String, dynamic>> scannedItems = [];
    final picker = ImagePicker();
    String dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    Future<void> pickAndScan(ImageSource src, StateSetter setD) async {
      final x = await picker.pickImage(source: src, imageQuality: 75, maxWidth: 1400);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      final f = kIsWeb ? null : File(x.path);
      setD(() {
        billPhoto = f;
        billPhotoBytes = bytes;
        billPhotoName = x.name.isNotEmpty ? x.name : 'bill.jpg';
        scanning = !kIsWeb;
        ocrStatusMsg = kIsWeb ? 'फोटो जुड़ गई है (वेब मोड) — कृपया विवरण भरें' : null;
      });
      if (kIsWeb || f == null) return;
      final ocr = await FuelSlipOcrService.scanSmart(f);
      setD(() {
        scanning = false;
        if (ocr.amount != null) {
          amountCtrl.text = ocr.amount!.toStringAsFixed(0);
        } else if (ocr.lineItems.isNotEmpty) {
          final sum = ocr.lineItems.fold<double>(0, (s, it) => s + ((it['amount'] as num?)?.toDouble() ?? 0));
          if (sum > 0) amountCtrl.text = sum.toStringAsFixed(0);
        }
        if (ocr.litres != null) litresCtrl.text = ocr.litres!.toString();
        if (ocr.rate != null) rateCtrl.text = ocr.rate!.toString();
        if (ocr.billNo?.isNotEmpty == true) billNoCtrl.text = ocr.billNo!;
        scannedItems = List<Map<String, dynamic>>.from(ocr.lineItems);
        if (ocr.itemsSummary?.isNotEmpty == true) {
          itemCtrl.text = ocr.itemsSummary!;
        } else if (scannedItems.isNotEmpty) {
          itemCtrl.text = scannedItems.map((it) => it['name']?.toString() ?? '').where((s) => s.isNotEmpty).join(', ');
        }
        if (ocr.vehicleHint?.isNotEmpty == true) {
          final vh = ocr.vehicleHint!.toLowerCase();
          final m = data.vehicles.where((v) =>
              v.registrationNo.toLowerCase().contains(vh) || v.name.toLowerCase().contains(vh));
          if (m.isNotEmpty) vehId = m.first.id;
        }
        if (ocr.shopOrPumpName?.isNotEmpty == true) {
          final sn = ocr.shopOrPumpName!.trim().toLowerCase();
          final sm = _suppliers.where((s) {
            final name = s['name']?.toString().toLowerCase() ?? '';
            return name.contains(sn) || sn.contains(name);
          });
          if (sm.isNotEmpty) {
            supplierId = sm.first['id'].toString();
          } else {
            // Auto-switch to New Supplier so bill NEVER wrongly goes into Himalaya Fuel Plaza!
            supplierId = '__NEW__';
            newShopCtrl.text = ocr.shopOrPumpName!.trim();
          }
        }
        ocrStatusMsg = ocr.hasAnyData
            ? '✨ पर्ची से डिटेल भर गई (${ocr.shopOrPumpName ?? 'OK'}) — ज़रूरत हो तो सुधारें'
            : 'फोटो जुड़ गई है — कृपया राशि व विवरण जांचें';
      });
    }

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 14,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('🧾 नया बिल / खरीदी (एडमिन)',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx, false)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // 1. Clean Photo Capture + Live Preview Card
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.primaryDark),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.darkNavy,
                                  foregroundColor: AppColors.primary,
                                  minimumSize: const Size(0, 44),
                                ),
                                icon: const Icon(Icons.camera_alt, size: 18),
                                label: const Text('📷 कैमरा', style: TextStyle(fontWeight: FontWeight.w900)),
                                onPressed: scanning ? null : () => pickAndScan(ImageSource.camera, setD),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  side: const BorderSide(color: AppColors.darkNavy),
                                ),
                                icon: const Icon(Icons.photo_library_outlined, size: 18, color: AppColors.darkNavy),
                                label: const Text('🖼️ गैलरी', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                                onPressed: scanning ? null : () => pickAndScan(ImageSource.gallery, setD),
                              ),
                            ),
                          ],
                        ),
                        if (scanning) ...[
                          const SizedBox(height: 8),
                          const LinearProgressIndicator(minHeight: 3),
                          const SizedBox(height: 4),
                          const Text('AI पर्ची पढ़ रहा है...', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        ],
                        if (billPhotoBytes != null) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.memory(billPhotoBytes!, height: 120, width: double.infinity, fit: BoxFit.cover),
                          ),
                        ],
                        if (ocrStatusMsg != null) ...[
                          const SizedBox(height: 6),
                          Text(ocrStatusMsg!,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success)),
                        ],
                      ],
                    ),
                  ),
                  // Auto-generated Multi-Item Bill Table when OCR detects line items!
                  if (scannedItems.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.darkNavy, width: 1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: const BoxDecoration(
                              color: AppColors.darkNavy,
                              borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
                            ),
                            child: const Row(
                              children: [
                                Expanded(flex: 4, child: Text('सामान / विवरण', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                Expanded(flex: 2, child: Text('मात्रा', textAlign: TextAlign.center, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                Expanded(flex: 2, child: Text('रेट', textAlign: TextAlign.center, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                Expanded(flex: 2, child: Text('राशि', textAlign: TextAlign.right, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              ],
                            ),
                          ),
                          ...scannedItems.map((it) => Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: const BoxDecoration(
                                  border: Border(top: BorderSide(color: AppColors.border, width: 0.6)),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(flex: 4, child: Text(it['name']?.toString() ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                                    Expanded(flex: 2, child: Text(it['qty']?.toString() ?? '-', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                                    Expanded(flex: 2, child: Text(it['rate'] != null ? '₹${it['rate']}' : '-', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                                    Expanded(flex: 2, child: Text(it['amount'] != null ? '₹${it['amount']}' : '-', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                                  ],
                                ),
                              )),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: supplierId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'पंप / दुकान चुनें *'),
                    items: [
                      ..._suppliers.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text(s['name']?.toString() ?? '-'))),
                      const DropdownMenuItem(
                        value: '__NEW__',
                        child: Text('➕ नई दुकान / पंप (ऑटो नया खाता बनेगा)', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                    onChanged: (v) => setD(() => supplierId = v ?? supplierId),
                  ),
                  if (supplierId == '__NEW__') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: newShopCtrl,
                      decoration: const InputDecoration(
                        labelText: 'नई दुकान / पंप का नाम *',
                        prefixIcon: Icon(Icons.store_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Bill Date Picker (allows backdated bills like Nov 2026!)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      final initDt = DateTime.tryParse(dateStr) ?? DateTime.now();
                      final pickedDt = await showDatePicker(
                        context: ctx,
                        initialDate: initDt.isAfter(DateTime.now()) ? DateTime.now() : initDt,
                        firstDate: DateTime(2023),
                        lastDate: DateTime.now(),
                      );
                      if (pickedDt != null) {
                        setD(() => dateStr = DateFormat('yyyy-MM-dd').format(pickedDt));
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: '📅 बिल की तारीख (बदलने के लिए टच करें)',
                        prefixIcon: Icon(Icons.calendar_today, size: 18),
                      ),
                      child: Text(dateStr, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (data.vehicles.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: vehId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'गाड़ी / मशीन'),
                            items: [
                              const DropdownMenuItem(value: null, child: Text('सामान्य')),
                              ...data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name, overflow: TextOverflow.ellipsis))),
                            ],
                            onChanged: (v) => setD(() => vehId = v),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: billNoCtrl,
                          decoration: const InputDecoration(labelText: 'बिल / पर्ची नं.'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: litresCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'लीटर (L)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: rateCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'रेट (₹/L)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'कुल राशि ₹ *'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  VoiceSearchField(
                    controller: itemCtrl,
                    language: 'hi',
                    hintText: 'क्या सामान / डीज़ल लिया? (बोलकर लिखें) *',
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('नकद / UPI दे दिया?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    subtitle: Text(isCash ? 'कैशबुक से घटेगा' : 'उधार खाते में जुड़ेगा', style: const TextStyle(fontSize: 11)),
                    value: isCash,
                    onChanged: (v) => setD(() => isCash = v),
                  ),
                  if (isCash) ...[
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
                    const SizedBox(height: 8),
                  ],
                  VoiceSearchField(
                    controller: notesCtrl,
                    language: 'hi',
                    hintText: 'अन्य विवरण / Narration (वैकल्पिक)...',
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.darkNavy,
                      minimumSize: const Size(double.infinity, 52),
                    ),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('बिल व फोटो सेव करें ✓', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (ok == true) {
      if (itemCtrl.text.trim().isEmpty || amt <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('कृपया सामान का विवरण और सही कुल राशि (₹) ज़रूर भरें!'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }
      if (supplierId == '__NEW__' && newShopCtrl.text.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('कृपया नई दुकान / पंप का नाम लिखें!'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }
      try {
        String? uploadedPhotoUrl;
        if (billPhotoBytes != null) {
          try {
            final up = await ApiClient.uploadBytes(
              bytes: billPhotoBytes!,
              filename: billPhotoName ?? 'bill.jpg',
              entityType: 'credit_part',
              entityId: supplierId == '__NEW__' ? 'new_shop' : supplierId,
              date: dateStr,
            );
            uploadedPhotoUrl = ((up['data'] as Map?)?['url'] ?? (up['data'] as Map?)?['fileUrl'])?.toString();
          } catch (_) {}
        }
        if (supplierId == '__NEW__') {
          final shopName = newShopCtrl.text.trim();
          await ApiClient.post('/credit-parts', body: {
            'date': dateStr,
            'shopName': shopName,
            'categoryKey': (double.tryParse(litresCtrl.text.trim()) ?? 0) > 0 ? 'fuel' : 'spare_parts',
            if (vehId != null) 'vehicleId': vehId,
            'itemDescription': itemCtrl.text.trim(),
            'billedAmount': amt,
            if ((double.tryParse(litresCtrl.text.trim()) ?? 0) > 0) 'fuelLitres': double.parse(litresCtrl.text.trim()),
            if ((double.tryParse(rateCtrl.text.trim()) ?? 0) > 0) 'unitRate': double.parse(rateCtrl.text.trim()),
            if (billNoCtrl.text.trim().isNotEmpty) 'billNo': billNoCtrl.text.trim(),
            if (uploadedPhotoUrl != null) 'billPhotoUrl': uploadedPhotoUrl,
            'isCashPurchase': isCash,
            'paymentMode': payMode,
            if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
          });
        } else {
          await ApiClient.post('/suppliers/$supplierId/purchase', body: {
            'date': dateStr,
            'vehicleId': vehId,
            'itemDescription': itemCtrl.text.trim(),
            'billedAmount': amt,
            if ((double.tryParse(litresCtrl.text.trim()) ?? 0) > 0) 'fuelLitres': double.parse(litresCtrl.text.trim()),
            if (billNoCtrl.text.trim().isNotEmpty) 'billNo': billNoCtrl.text.trim(),
            if (uploadedPhotoUrl != null) 'billPhotoUrl': uploadedPhotoUrl,
            'isCashPurchase': isCash,
            'paymentMode': payMode,
            if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
          });
        }
        await _loadAllTabs();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('बिल और फोटो सफलतापूर्वक सेव हो गए ✅'), backgroundColor: AppColors.success),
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

  Future<void> _editPurchaseDialog(Map<String, dynamic> p) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminBillPreviewScreen(
          suppliers: _suppliers,
          existingBill: p,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _loadAllTabs();
    }
  }

  Future<void> _legacyUnusedEditPurchaseDialog(Map<String, dynamic> p) async {
    String dateStr = p['date']?.toString() ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
    final itemCtrl = TextEditingController(text: p['itemDescription']?.toString() ?? '');
    final amtCtrl = TextEditingController(text: (p['billedAmount'] ?? '').toString());
    final billNoCtrl = TextEditingController(text: p['billNo']?.toString() ?? '');
    bool markPaidNow = false;
    String payMode = 'upi';
    final alreadyPaid = p['isCashPurchase'] == true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('✏️ बिल सुधारें — ${p['supplierName'] ?? p['shopName'] ?? ''}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                    decoration: const InputDecoration(labelText: '📅 तारीख', prefixIcon: Icon(Icons.calendar_today, size: 16)),
                    child: Text(dateStr, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(controller: itemCtrl, decoration: const InputDecoration(labelText: 'सामान / विवरण *')),
                const SizedBox(height: 8),
                TextField(
                  controller: amtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'कुल राशि ₹ *'),
                ),
                const SizedBox(height: 8),
                TextField(controller: billNoCtrl, decoration: const InputDecoration(labelText: 'बिल नं.')),
                if (!alreadyPaid) ...[
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('✅ भुगतान हो गया?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    value: markPaidNow,
                    onChanged: (v) => setD(() => markPaidNow = v),
                  ),
                  if (markPaidNow)
                    DropdownButtonFormField<String>(
                      value: payMode,
                      decoration: const InputDecoration(labelText: 'माध्यम'),
                      items: const [
                        DropdownMenuItem(value: 'upi', child: Text('UPI / PhonePe')),
                        DropdownMenuItem(value: 'cash', child: Text('नकद (Cash)')),
                        DropdownMenuItem(value: 'bank', child: Text('बैंक (Bank)')),
                      ],
                      onChanged: (v) => setD(() => payMode = v ?? 'upi'),
                    ),
                ],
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
      try {
        await ApiClient.put('/credit-parts/${p['id']}', body: {
          'date': dateStr,
          'itemDescription': itemCtrl.text.trim(),
          'billedAmount': double.tryParse(amtCtrl.text.trim()) ?? 0,
          'billNo': billNoCtrl.text.trim().isEmpty ? null : billNoCtrl.text.trim(),
          if (markPaidNow) 'markPaidNow': true,
          if (markPaidNow) 'paymentMode': payMode,
        });
        await _loadAllTabs();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('बिल अपडेट हो गया ✅'), backgroundColor: AppColors.success),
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

  IconData _typeIcon(String? type) {
    switch (type) {
      case 'diesel_pump':
        return Icons.local_gas_station;
      case 'tyre':
        return Icons.tire_repair;
      case 'mechanic':
        return Icons.handyman_outlined;
      case 'oil_grease':
        return Icons.oil_barrel_outlined;
      default:
        return Icons.storefront_outlined;
    }
  }

  void _showBillPhoto(String rawUrl) {
    showFullPhotoDialog(context, rawUrl, title: 'बिल / पर्ची फोटो');
  }

  Future<void> _showAddSupplierDialog() async {
    final nameCtrl = TextEditingController();
    final ownerCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final villageCtrl = TextEditingController();
    final openCtrl = TextEditingController(text: '0');
    String type = 'diesel_pump';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('नई दुकान / पेट्रोल पंप जोड़ें'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'पंप / दुकान का नाम * (जैसे: मोनुजी द्विवेदी)'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'प्रकार'),
                  items: _supplierTypes.map((t) => DropdownMenuItem(value: t.$1, child: Text(t.$2))).toList(),
                  onChanged: (v) => setD(() => type = v ?? 'diesel_pump'),
                ),
                const SizedBox(height: 8),
                TextField(controller: ownerCtrl, decoration: const InputDecoration(labelText: 'मालिक का नाम (optional)')),
                const SizedBox(height: 8),
                TextField(controller: mobileCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'मोबाइल (optional)')),
                const SizedBox(height: 8),
                TextField(controller: villageCtrl, decoration: const InputDecoration(labelText: 'गाँव / शहर (optional)')),
                const SizedBox(height: 8),
                TextField(
                  controller: openCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'पुराना बाकी / प्रारंभिक शेष (₹)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('खाता बनाएं')),
          ],
        ),
      ),
    );

    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      await ApiClient.post('/suppliers', body: {
        'name': nameCtrl.text.trim(),
        'type': type,
        if (ownerCtrl.text.trim().isNotEmpty) 'ownerName': ownerCtrl.text.trim(),
        if (mobileCtrl.text.trim().isNotEmpty) 'mobile': mobileCtrl.text.trim(),
        if (villageCtrl.text.trim().isNotEmpty) 'village': villageCtrl.text.trim(),
        'openingBalance': double.tryParse(openCtrl.text.trim()) ?? 0,
      });
      await _loadSuppliers();
      if (mounted) {
        await Future.wait([
          context.read<AppDataProvider>().loadSuppliers(),
          context.read<AppDataProvider>().loadDashboard(),
        ]);
      }
    }
  }

  Future<void> _showPurchaseFilterSheet() async {
    final data = context.read<AppDataProvider>();
    String? tFrom = _pFrom;
    String? tTo = _pTo;
    String? tVeh = _pVehicleId;
    String? tSup = _pSupplierId;
    String? tCat = _pCategoryKey;
    String? tDrv = _pDriverId;
    String tMode = _pPaymentMode;
    String tStatus = _pStatus;

    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('खरीदी फ़िल्टर (All Filters)', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                    TextButton(
                      onPressed: () {
                        setS(() {
                          tFrom = null;
                          tTo = null;
                          tVeh = null;
                          tSup = null;
                          tCat = null;
                          tDrv = null;
                          tMode = 'all';
                          tStatus = 'all';
                        });
                      },
                      child: const Text('सब साफ़ करें', style: TextStyle(color: AppColors.danger)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.date_range),
                  label: Text(tFrom != null && tTo != null ? '$tFrom → $tTo' : 'तारीख चुनें (Date Range)'),
                  onPressed: () async {
                    final now = DateTime.now();
                    final picked = await showDateRangePicker(
                      context: ctx,
                      firstDate: DateTime(2023),
                      lastDate: now.add(const Duration(days: 30)),
                    );
                    if (picked != null) {
                      setS(() {
                        tFrom = DateFormat('yyyy-MM-dd').format(picked.start);
                        tTo = DateFormat('yyyy-MM-dd').format(picked.end);
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  value: tVeh,
                  decoration: const InputDecoration(labelText: 'गाड़ी / मशीन'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('सभी गाड़ी')),
                    ...data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))),
                  ],
                  onChanged: (v) => setS(() => tVeh = v),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  value: tSup,
                  decoration: const InputDecoration(labelText: 'पंप / दुकान (Supplier)'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('सभी दुकानें / पंप')),
                    ..._suppliers.map((s) => DropdownMenuItem(value: s['id']?.toString(), child: Text(s['name']?.toString() ?? ''))),
                  ],
                  onChanged: (v) => setS(() => tSup = v),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  value: tCat,
                  decoration: const InputDecoration(labelText: 'कैटेगरी'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('सभी कैटेगरी')),
                    ..._categories.map((c) => DropdownMenuItem(value: c.$1, child: Text(c.$2))),
                  ],
                  onChanged: (v) => setS(() => tCat = v),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  value: tDrv,
                  decoration: const InputDecoration(labelText: 'ड्राइवर'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('सभी ड्राइवर')),
                    ...data.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))),
                  ],
                  onChanged: (v) => setS(() => tDrv = v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: tMode,
                        decoration: const InputDecoration(labelText: 'माध्यम'),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('सभी')),
                          DropdownMenuItem(value: 'credit', child: Text('उधार')),
                          DropdownMenuItem(value: 'cash', child: Text('Cash')),
                          DropdownMenuItem(value: 'upi', child: Text('UPI')),
                          DropdownMenuItem(value: 'bank', child: Text('Bank')),
                        ],
                        onChanged: (v) => setS(() => tMode = v ?? 'all'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: tStatus,
                        decoration: const InputDecoration(labelText: 'स्थिति'),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('सभी')),
                          DropdownMenuItem(value: 'billed', child: Text('पक्का बिल')),
                          DropdownMenuItem(value: 'pending_bill', child: Text('बाकी बिल')),
                        ],
                        onChanged: (v) => setS(() => tStatus = v ?? 'all'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.darkNavy,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('फ़िल्टर लागू करें', style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (apply == true) {
      setState(() {
        _pFrom = tFrom;
        _pTo = tTo;
        _pVehicleId = tVeh;
        _pSupplierId = tSup;
        _pCategoryKey = tCat;
        _pDriverId = tDrv;
        _pPaymentMode = tMode;
        _pStatus = tStatus;
      });
      await _loadPurchases();
    }
  }

  Future<void> _reconcileBill(CreditPartModel cp) async {
    final amountCtrl = TextEditingController();
    final billCtrl = TextEditingController(text: cp.billNo ?? '');
    bool isCash = false;
    String mode = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('बिल राशि दर्ज करें — ${cp.shopName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('सामान: ${cp.itemDescription}', style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'पक्का बिल अमाउंट (₹) *'),
              ),
              const SizedBox(height: 10),
              TextField(controller: billCtrl, decoration: const InputDecoration(labelText: 'बिल नंबर (वैकल्पिक)')),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('अभी नकद / UPI भुगतान किया?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                subtitle: Text(isCash ? 'खाते में जमा + कैशबुक से घटेगा' : 'उधार — दुकान खाते में जुड़ेगा',
                    style: const TextStyle(fontSize: 11)),
                value: isCash,
                onChanged: (v) => setD(() => isCash = v),
              ),
              if (isCash)
                DropdownButtonFormField<String>(
                  value: mode,
                  decoration: const InputDecoration(labelText: 'पेमेंट मोड'),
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
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('खाते में जोड़ें')),
          ],
        ),
      ),
    );

    if (ok == true && (double.tryParse(amountCtrl.text.trim()) ?? 0) > 0) {
      await ApiClient.post('/credit-parts/${cp.id}/reconcile', body: {
        'amount': double.parse(amountCtrl.text.trim()),
        'billNo': billCtrl.text.trim().isEmpty ? null : billCtrl.text.trim(),
        'billedDate': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'isCashPurchase': isCash,
        'paymentMode': mode,
      });
      final data = context.read<AppDataProvider>();
      await Future.wait([
        _loadAllTabs(),
        data.loadExpenses().catchError((_) {}),
        data.loadAlerts().catchError((_) {}),
        data.loadDashboard().catchError((_) {}),
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('बिल कन्फर्म हुआ और खाताबही व खर्च में जुड़ गया ✓'), backgroundColor: AppColors.success),
        );
      }
    }
  }

  int get _activePurchaseFiltersCount {
    int n = 0;
    if (_pFrom != null) n++;
    if (_pVehicleId != null) n++;
    if (_pSupplierId != null) n++;
    if (_pCategoryKey != null) n++;
    if (_pDriverId != null) n++;
    if (_pPaymentMode != 'all') n++;
    if (_pStatus != 'all') n++;
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final pendingList = data.creditParts.where((c) => c.isPending).toList();

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.darkNavy,
          icon: const Icon(Icons.add_business),
          label: const Text('नई दुकान / पंप', style: TextStyle(fontWeight: FontWeight.w900)),
          onPressed: _showAddSupplierDialog,
        ),
        body: Column(
          children: [
            Container(
              color: AppColors.darkNavy,
              child: TabBar(
                indicatorColor: AppColors.primary,
                indicatorWeight: 3,
                labelColor: AppColors.primary,
                unselectedLabelColor: Colors.white70,
                labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                tabs: [
                  const Tab(text: 'खाते (पंप/दुकान)'),
                  const Tab(text: 'सभी खरीदी'),
                  Tab(text: 'बाकी बिल (${pendingList.length})'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildSuppliersTab(),
                  _buildAllPurchasesTab(),
                  _buildPendingBillsTab(pendingList),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuppliersTab() {
    final totalPayable = ((_supplierSummary['totalPayableAll'] as num?)?.toDouble() ?? 0);
    return RefreshIndicator(
      onRefresh: _loadSuppliers,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
        children: [
          AppCard(
            color: AppColors.primary,
            borderColor: AppColors.primaryDark,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('कुल दुकान / पंप को देना (Payable)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                    Text('₹${_fmt(totalPayable)}',
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('खाते: ${_suppliers.length}',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                    Text('बाकी बिल: ${_supplierSummary['pendingBillsAll'] ?? 0}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.darkNavy)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 1-TAP ADMIN ADD PURCHASE BILL BUTTON (So Admin never has to hunt to add parts/diesel bills!)
          if (_suppliers.isNotEmpty) ...[
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.darkNavy,
                minimumSize: const Size(double.infinity, 48),
              ),
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 20),
              label: const Text('+ नया बिल / खरीदी जोड़ें (एडमिन)',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
              onPressed: _quickAdminPurchaseDialog,
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _supplierSearchCtrl,
            decoration: InputDecoration(
              hintText: 'पंप / दुकान का नाम, गाँव या मोबाइल खोजें...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _supplierSearchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _supplierSearchCtrl.clear();
                        _loadSuppliers();
                      },
                    )
                  : null,
            ),
            onSubmitted: (_) => _loadSuppliers(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _filterChip('सभी', _supplierTypeFilter == 'all' && !_dueOnly, () {
                  setState(() {
                    _supplierTypeFilter = 'all';
                    _dueOnly = false;
                  });
                  _loadSuppliers();
                }),
                _filterChip('⛽ डीज़ल पंप', _supplierTypeFilter == 'diesel_pump', () {
                  setState(() => _supplierTypeFilter = _supplierTypeFilter == 'diesel_pump' ? 'all' : 'diesel_pump');
                  _loadSuppliers();
                }),
                _filterChip('🔧 पार्ट्स', _supplierTypeFilter == 'spare_parts', () {
                  setState(() => _supplierTypeFilter = _supplierTypeFilter == 'spare_parts' ? 'all' : 'spare_parts');
                  _loadSuppliers();
                }),
                _filterChip('🛞 टायर', _supplierTypeFilter == 'tyre', () {
                  setState(() => _supplierTypeFilter = _supplierTypeFilter == 'tyre' ? 'all' : 'tyre');
                  _loadSuppliers();
                }),
                _filterChip('🛠️ मिस्त्री', _supplierTypeFilter == 'mechanic', () {
                  setState(() => _supplierTypeFilter = _supplierTypeFilter == 'mechanic' ? 'all' : 'mechanic');
                  _loadSuppliers();
                }),
                _filterChip('केवल बाकी वाले', _dueOnly, () {
                  setState(() => _dueOnly = !_dueOnly);
                  _loadSuppliers();
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (_loadingSuppliers)
            const Padding(padding: EdgeInsets.all(24), child: LoadingView(message: 'खाते लोड हो रहे हैं...'))
          else if (_suppliers.isEmpty)
            const EmptyState(
              icon: Icons.storefront_outlined,
              message: 'अभी कोई पंप या दुकान खाता नहीं है।\nनीचे "+ नई दुकान / पंप" से खाता बनाएं।',
            )
          else
            ..._suppliers.map((s) {
              final payable = ((s['payableDue'] as num?)?.toDouble() ?? 0);
              final pendingBills = ((s['pendingBillCount'] as num?)?.toInt() ?? 0);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SupplierDetailScreen(
                          supplierId: s['id'].toString(),
                          initialName: s['name']?.toString(),
                        ),
                      ),
                    );
                    await _loadAllTabs();
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(_typeIcon(s['type']?.toString()), color: AppColors.darkNavy, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s['name']?.toString() ?? '-',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                            ),
                            Text(
                              [s['village'], s['mobile']].where((e) => e != null && e.toString().isNotEmpty).join(' • '),
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'खरीदी: ₹${_fmt(s['totalPurchase'])} • भुगतान: ₹${_fmt(s['totalPaid'])}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '₹${_fmt(payable)}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: payable > 0 ? AppColors.danger : AppColors.success,
                            ),
                          ),
                          const Text('देना बाकी', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                          if (pendingBills > 0) ...[
                            const SizedBox(height: 4),
                            StatusBadge.warning('$pendingBills बिल'),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAllPurchasesTab() {
    final activeFilters = _activePurchaseFiltersCount;
    return RefreshIndicator(
      onRefresh: _loadPurchases,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _purchaseSearchCtrl,
                  decoration: InputDecoration(
                    hintText: 'सामान / पंप / बिल नं. खोजें...',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: _purchaseSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _purchaseSearchCtrl.clear();
                              _loadPurchases();
                            },
                          )
                        : null,
                  ),
                  onSubmitted: (_) => _loadPurchases(),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: activeFilters > 0 ? AppColors.darkNavy : AppColors.primaryLight,
                  foregroundColor: activeFilters > 0 ? AppColors.primary : AppColors.darkNavy,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                icon: const Icon(Icons.tune, size: 18),
                label: Text(activeFilters > 0 ? 'फ़िल्टर ($activeFilters)' : 'फ़िल्टर',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                onPressed: _showPurchaseFilterSheet,
              ),
            ],
          ),
          const SizedBox(height: 10),
          AppCard(
            color: AppColors.primaryLight,
            borderColor: AppColors.primaryDark,
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                Text('कुल: ₹${_fmt(_purchaseSummary['totalCost'])}',
                    style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                Text('डीज़ल: ${((_purchaseSummary['totalLitres'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)} L',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('उधार: ₹${_fmt(_purchaseSummary['creditCost'])}',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.danger)),
                Text('नकद: ₹${_fmt(_purchaseSummary['cashPaidCost'])}',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.success)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (_loadingPurchases)
            const Padding(padding: EdgeInsets.all(24), child: LoadingView(message: 'खरीदी लोड हो रही है...'))
          else if (_purchases.isEmpty)
            const EmptyState(icon: Icons.receipt_long_outlined, message: 'इस फ़िल्टर में कोई खरीदी नहीं मिली।')
          else
            ..._purchases.map((p) {
              final isPending = p['status'] == 'pending_bill';
              final photoUrl = p['billPhotoUrl']?.toString();
              final litres = (p['fuelLitres'] as num?)?.toDouble();
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${p['supplierName'] ?? p['shopName'] ?? '-'} • ${p['itemDescription'] ?? '-'}${litres != null ? ' (${litres.toStringAsFixed(1)}L)' : ''}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                          ),
                          isPending
                              ? StatusBadge.warning('बाकी बिल')
                              : StatusBadge.success('₹${_fmt(p['billedAmount'])}'),
                          if (photoUrl != null && photoUrl.isNotEmpty)
                            IconButton(
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.only(left: 6),
                              icon: const Icon(Icons.photo_camera_back, size: 19, color: AppColors.darkNavy),
                              onPressed: () => _showBillPhoto(photoUrl),
                            ),
                          IconButton(
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.only(left: 6),
                            icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.darkNavy),
                            onPressed: () => _editPurchaseDialog(Map<String, dynamic>.from(p as Map)),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.only(left: 6),
                            icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                            onPressed: () => deleteWithBackup(
                              context,
                              apiPath: '/credit-parts/${p['id']}',
                              entityType: 'credit_part',
                              originalId: p['id'].toString(),
                              label: '${p['supplierName'] ?? ''} — ${p['itemDescription'] ?? ''}',
                              onSuccess: _loadAllTabs,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${p['date'] ?? '-'} • गाड़ी: ${p['vehicleName'] ?? '-'} • ड्राइवर: ${p['driverName'] ?? '-'}${p['billNo'] != null ? ' • बिल #${p['billNo']}' : ''}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildPendingBillsTab(List<CreditPartModel> pendingList) {
    if (pendingList.isEmpty) {
      return const EmptyState(
        icon: Icons.check_circle_outline,
        message: 'कोई बाकी बिल नहीं है — सब हिसाब अपडेट है ✓',
      );
    }
    return RefreshIndicator(
      onRefresh: _loadAllTabs,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
        itemCount: pendingList.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final cp = pendingList[i];
          return AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(cp.shopName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                    StatusBadge.warning('बिल बाकी'),
                    if (cp.billPhotoUrl != null && cp.billPhotoUrl!.isNotEmpty)
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.only(left: 6),
                        icon: const Icon(Icons.photo_camera_back, size: 19, color: AppColors.darkNavy),
                        onPressed: () => _showBillPhoto(cp.billPhotoUrl!),
                      ),
                    IconButton(
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.only(left: 6),
                      icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                      onPressed: () => deleteWithBackup(
                        context,
                        apiPath: '/credit-parts/${cp.id}',
                        entityType: 'credit_part',
                        originalId: cp.id,
                        label: '${cp.shopName} — ${cp.itemDescription}',
                        onSuccess: _loadAllTabs,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('सामान: ${cp.itemDescription}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${cp.date} • वाहन: ${cp.vehicleName ?? "-"} • ड्राइवर: ${cp.driverName ?? "-"}',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.darkNavy,
                    minimumSize: const Size(double.infinity, 44),
                  ),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('बिल राशि दर्ज करें व खाते में जोड़ें', style: TextStyle(fontWeight: FontWeight.w900)),
                  onPressed: () => _reconcileBill(cp),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : AppColors.darkNavy,
          ),
        ),
        selected: selected,
        selectedColor: AppColors.darkNavy,
        backgroundColor: AppColors.card,
        onSelected: (_) => onTap(),
      ),
    );
  }
}
