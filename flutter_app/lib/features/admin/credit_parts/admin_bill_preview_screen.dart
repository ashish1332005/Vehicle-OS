import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/fuel_slip_ocr_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';

class _EditableBillRow {
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController rateCtrl;
  final TextEditingController amountCtrl;

  _EditableBillRow({String name = '', String qty = '1', String rate = '', String amount = ''})
      : nameCtrl = TextEditingController(text: name),
        qtyCtrl = TextEditingController(text: qty),
        rateCtrl = TextEditingController(text: rate),
        amountCtrl = TextEditingController(text: amount);

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
    rateCtrl.dispose();
    amountCtrl.dispose();
  }
}

/// Clean Full-Screen Editable Table Preview for Udhar Parts / Diesel Bills:
/// - Photo -> AI OCR fetches Real Bill Date, Shop Name, Bill No & ALL Line Items
/// - 100% Editable Table with Auto-Math (Qty x Rate = Amount, Auto Grand Total)
/// - Smart Shop Match Banner (Existing Shop vs Auto-Create New Shop)
/// - 3 Big Payment Buttons: 🔴 उधार | 💵 नकद | 📱 UPI (Zero confusing switches!)
class AdminBillPreviewScreen extends StatefulWidget {
  final List<Map<String, dynamic>> suppliers;
  final String? initialSupplierId;
  final Map<String, dynamic>? existingBill; // Non-null when editing!

  const AdminBillPreviewScreen({
    super.key,
    required this.suppliers,
    this.initialSupplierId,
    this.existingBill,
  });

  @override
  State<AdminBillPreviewScreen> createState() => _AdminBillPreviewScreenState();
}

class _AdminBillPreviewScreenState extends State<AdminBillPreviewScreen> {
  final _picker = ImagePicker();
  late String _supplierId;
  final _newShopCtrl = TextEditingController();
  String? _vehicleId;
  late String _billDate;
  late final String _entryDate;
  final _billNoCtrl = TextEditingController();
  final _litresCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _grandTotalCtrl = TextEditingController();

  final List<_EditableBillRow> _rows = [];
  String _payStatus = 'credit'; // 'credit' | 'cash' | 'upi'
  Uint8List? _photoBytes;
  String? _photoName;
  bool _scanning = false;
  bool _saving = false;
  String? _ocrBanner;
  double? _ocrScannedTotal;

  bool get _isEdit => widget.existingBill != null;

  @override
  void initState() {
    super.initState();
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    _entryDate = widget.existingBill?['entryDate']?.toString() ?? today;
    _billDate = widget.existingBill?['date']?.toString() ?? today;

    if (widget.initialSupplierId != null &&
        widget.suppliers.any((s) => s['id']?.toString() == widget.initialSupplierId)) {
      _supplierId = widget.initialSupplierId!;
    } else if (widget.existingBill?['supplierId'] != null &&
        widget.suppliers.any((s) => s['id']?.toString() == widget.existingBill!['supplierId'].toString())) {
      _supplierId = widget.existingBill!['supplierId'].toString();
    } else if (widget.suppliers.isNotEmpty) {
      _supplierId = widget.suppliers.first['id'].toString();
    } else {
      _supplierId = '__NEW__';
    }

    final eb = widget.existingBill;
    if (eb != null) {
      _vehicleId = eb['vehicleId']?.toString();
      _billNoCtrl.text = eb['billNo']?.toString() ?? '';
      _notesCtrl.text = eb['notes']?.toString() ?? '';
      if (eb['fuelLitres'] != null) _litresCtrl.text = eb['fuelLitres'].toString();
      final isCash = eb['isCashPurchase'] == true;
      final pm = eb['paymentMode']?.toString() ?? '';
      _payStatus = isCash ? (pm == 'upi' || pm == 'bank' ? 'upi' : 'cash') : 'credit';

      final existingItems = (eb['lineItems'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      if (existingItems.isNotEmpty) {
        for (final it in existingItems) {
          _rows.add(_EditableBillRow(
            name: it['name']?.toString() ?? '',
            qty: (it['qty'] ?? '1').toString(),
            rate: it['rate'] != null ? it['rate'].toString() : '',
            amount: it['amount'] != null ? it['amount'].toString() : '',
          ));
        }
      } else {
        final amt = ((eb['billedAmount'] ?? eb['debit']) as num?)?.toDouble() ?? 0;
        _rows.add(_EditableBillRow(
          name: eb['itemDescription']?.toString() ?? '',
          qty: eb['fuelLitres'] != null ? eb['fuelLitres'].toString() : '1',
          rate: eb['unitRate'] != null ? eb['unitRate'].toString() : (amt > 0 ? amt.toStringAsFixed(0) : ''),
          amount: amt > 0 ? amt.toStringAsFixed(0) : '',
        ));
      }
      _recalcGrandTotal();
    } else {
      _rows.add(_EditableBillRow());
    }
  }

  @override
  void dispose() {
    _newShopCtrl.dispose();
    _billNoCtrl.dispose();
    _litresCtrl.dispose();
    _notesCtrl.dispose();
    _grandTotalCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  double get _rowsSum {
    double s = 0;
    for (final r in _rows) {
      s += double.tryParse(r.amountCtrl.text.trim()) ?? 0;
    }
    return s;
  }

  void _recalcRow(_EditableBillRow r) {
    final q = double.tryParse(r.qtyCtrl.text.trim());
    final rt = double.tryParse(r.rateCtrl.text.trim());
    if (q != null && rt != null && q > 0 && rt > 0) {
      r.amountCtrl.text = (q * rt).round().toString();
    }
    _recalcGrandTotal();
  }

  void _recalcGrandTotal() {
    final sum = _rowsSum;
    if (sum > 0) {
      _grandTotalCtrl.text = sum.round().toString();
    }
    if (mounted) setState(() {});
  }

  Future<void> _pickAndScan(ImageSource src) async {
    final x = await _picker.pickImage(source: src, imageQuality: 78, maxWidth: 1500);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    final fname = x.name.isNotEmpty ? x.name : 'bill.jpg';
    setState(() {
      _photoBytes = bytes;
      _photoName = fname;
      _scanning = true;
      _ocrBanner = null;
      _ocrScannedTotal = null;
    });
    try {
      final ocr = kIsWeb
          ? await FuelSlipOcrService.scanBytes(bytes, fname, mode: 'auto')
          : await FuelSlipOcrService.scanSmart(File(x.path), mode: 'auto');
      if (!mounted) return;
      final data = context.read<AppDataProvider>();

      setState(() {
        if (ocr.billDate != null && ocr.billDate!.isNotEmpty) {
          _billDate = ocr.billDate!;
        }
        if (ocr.billNo?.isNotEmpty == true) _billNoCtrl.text = ocr.billNo!;
        if (ocr.litres != null && ocr.litres! > 0) _litresCtrl.text = ocr.litres!.toString();
        if (ocr.amount != null && ocr.amount! > 0) {
          _ocrScannedTotal = ocr.amount;
          _grandTotalCtrl.text = ocr.amount!.round().toString();
        }
        if (ocr.vehicleHint?.isNotEmpty == true) {
          final vh = ocr.vehicleHint!.toLowerCase();
          final m = data.vehicles.where(
              (v) => v.registrationNo.toLowerCase().contains(vh) || v.name.toLowerCase().contains(vh));
          if (m.isNotEmpty) _vehicleId = m.first.id;
        }
        if (ocr.shopOrPumpName?.isNotEmpty == true) {
          final sn = ocr.shopOrPumpName!.trim().toLowerCase();
          final sm = widget.suppliers.where((s) {
            final name = s['name']?.toString().toLowerCase() ?? '';
            return name.contains(sn) || sn.contains(name);
          });
          if (sm.isNotEmpty) {
            _supplierId = sm.first['id'].toString();
          } else {
            _supplierId = '__NEW__';
            _newShopCtrl.text = ocr.shopOrPumpName!.trim();
          }
        }

        // Populate Editable Preview Table rows from OCR lineItems!
        for (final r in _rows) {
          r.dispose();
        }
        _rows.clear();
        if (ocr.lineItems.isNotEmpty) {
          for (final it in ocr.lineItems) {
            final q = it['qty'] != null ? it['qty'].toString() : '1';
            final rt = it['rate'] != null ? it['rate'].toString() : '';
            final am = it['amount'] != null ? it['amount'].toString() : '';
            _rows.add(_EditableBillRow(
              name: it['name']?.toString() ?? '',
              qty: q,
              rate: rt,
              amount: am,
            ));
          }
        } else {
          final name = ocr.itemsSummary?.isNotEmpty == true
              ? ocr.itemsSummary!
              : (ocr.litres != null ? 'डीज़ल' : '');
          _rows.add(_EditableBillRow(
            name: name,
            qty: ocr.litres != null ? ocr.litres!.toString() : '1',
            rate: ocr.rate != null ? ocr.rate!.toString() : '',
            amount: ocr.amount != null ? ocr.amount!.round().toString() : '',
          ));
        }
        if (_rowsSum > 0) _grandTotalCtrl.text = _rowsSum.round().toString();
        _ocrBanner = ocr.hasAnyData
            ? '✨ बिल से पूरा डेटा टेबल में भर गया — कृपया जांचें या सीधे एडिट करें!'
            : 'फोटो जुड़ गई है — कृपया टेबल में विवरण भरें।';
      });
    } catch (_) {
      if (mounted) setState(() => _ocrBanner = 'फोटो जुड़ गई है — कृपया टेबल में विवरण भरें।');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _save({bool allowDuplicate = false}) async {
    final items = _rows
        .map((r) => {
              'name': r.nameCtrl.text.trim(),
              'qty': double.tryParse(r.qtyCtrl.text.trim()) ?? 1,
              'rate': double.tryParse(r.rateCtrl.text.trim()),
              'amount': double.tryParse(r.amountCtrl.text.trim()) ?? 0,
            })
        .where((it) => (it['name'] as String).isNotEmpty || ((it['amount'] as double) > 0))
        .toList();

    final totalAmt = double.tryParse(_grandTotalCtrl.text.trim()) ?? _rowsSum;
    if (items.isEmpty || totalAmt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('कृपया कम से कम 1 सामान और सही कुल राशि (₹) दर्ज करें!'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }
    if (!_isEdit && _supplierId == '__NEW__' && _newShopCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('कृपया नई दुकान / पंप का नाम लिखें!'), backgroundColor: AppColors.danger),
      );
      return;
    }

    final summaryDesc = items
        .map((it) => (it['name'] as String).isNotEmpty ? it['name'] as String : 'सामान')
        .join(', ');
    final litres = double.tryParse(_litresCtrl.text.trim());
    final isCash = _payStatus != 'credit';
    final payMode = _payStatus == 'upi' ? 'upi' : 'cash';

    setState(() => _saving = true);
    try {
      String? uploadedUrl;
      if (_photoBytes != null) {
        try {
          final up = await ApiClient.uploadBytes(
            bytes: _photoBytes!,
            filename: _photoName ?? 'bill.jpg',
            entityType: 'credit_part',
            entityId: _supplierId == '__NEW__' ? 'new_shop' : _supplierId,
            date: _billDate,
          );
          uploadedUrl = ((up['data'] as Map?)?['url'] ?? (up['data'] as Map?)?['fileUrl'])?.toString();
        } catch (_) {}
      }

      if (_isEdit) {
        final rawId = (widget.existingBill!['rawId'] ?? widget.existingBill!['id']).toString();
        final wasPaid = widget.existingBill!['isCashPurchase'] == true;
        await ApiClient.put('/credit-parts/$rawId', body: {
          'date': _billDate,
          'itemDescription': summaryDesc,
          'lineItems': items,
          'billedAmount': totalAmt,
          if (litres != null && litres > 0) 'fuelLitres': litres,
          'billNo': _billNoCtrl.text.trim().isEmpty ? null : _billNoCtrl.text.trim(),
          'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
          if (isCash && !wasPaid) 'markPaidNow': true,
          if (isCash && !wasPaid) 'paymentMode': payMode,
          if (isCash && !wasPaid) 'paidDate': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        });
      } else if (_supplierId == '__NEW__') {
        await ApiClient.post('/credit-parts', body: {
          'date': _billDate,
          'entryDate': _entryDate,
          'shopName': _newShopCtrl.text.trim(),
          'categoryKey': (litres != null && litres > 0) ? 'fuel' : 'spare_parts',
          if (_vehicleId != null) 'vehicleId': _vehicleId,
          'itemDescription': summaryDesc,
          'lineItems': items,
          'billedAmount': totalAmt,
          if (litres != null && litres > 0) 'fuelLitres': litres,
          if (_billNoCtrl.text.trim().isNotEmpty) 'billNo': _billNoCtrl.text.trim(),
          if (uploadedUrl != null) 'billPhotoUrl': uploadedUrl,
          'isCashPurchase': isCash,
          'paymentMode': payMode,
          if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
          'allowDuplicate': allowDuplicate,
        });
      } else {
        await ApiClient.post('/suppliers/$_supplierId/purchase', body: {
          'date': _billDate,
          'entryDate': _entryDate,
          'vehicleId': _vehicleId,
          'itemDescription': summaryDesc,
          'lineItems': items,
          'billedAmount': totalAmt,
          if (litres != null && litres > 0) 'fuelLitres': litres,
          if (_billNoCtrl.text.trim().isNotEmpty) 'billNo': _billNoCtrl.text.trim(),
          if (uploadedUrl != null) 'billPhotoUrl': uploadedUrl,
          'isCashPurchase': isCash,
          'paymentMode': payMode,
          if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
          'allowDuplicate': allowDuplicate,
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isEdit ? 'बिल अपडेट हो गया ✅' : 'बिल व टेबल सेव हो गए ✅'),
            backgroundColor: AppColors.success,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (e is ApiException && e.statusCode == 409 && !allowDuplicate && mounted) {
        final retry = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text('⚠️ डुप्लीकेट बिल चेतावनी'),
            content: Text('${e.message}\n\nक्या आप फिर भी यह बिल सेव करना चाहते हैं?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द करें')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning, foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('हाँ, फिर भी सेव करें'),
              ),
            ],
          ),
        );
        if (retry == true) {
          setState(() => _saving = false);
          await _save(allowDuplicate: true);
          return;
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final selectedSupplierName = _supplierId == '__NEW__'
        ? (_newShopCtrl.text.trim().isEmpty ? 'नई दुकान' : _newShopCtrl.text.trim())
        : (widget.suppliers.firstWhere(
              (s) => s['id']?.toString() == _supplierId,
              orElse: () => {'name': '-'},
            )['name']?.toString() ??
            '-');
    final mismatch = _ocrScannedTotal != null &&
        _rowsSum > 0 &&
        (_ocrScannedTotal! - _rowsSum).abs() > 2;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '✏️ बिल सुधारें (टेबल प्रीव्यू)' : '🧾 नया बिल — टेबल प्रीव्यू'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
        children: [
          // 1. Photo Capture & AI Scan Card
          if (!_isEdit)
            AppCard(
              color: AppColors.primaryLight,
              borderColor: AppColors.primaryDark,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.darkNavy,
                            foregroundColor: AppColors.primary,
                            minimumSize: const Size(0, 46),
                          ),
                          icon: const Icon(Icons.camera_alt, size: 19),
                          label: const Text('📷 कैमरा से स्कैन', style: TextStyle(fontWeight: FontWeight.w900)),
                          onPressed: _scanning ? null : () => _pickAndScan(ImageSource.camera),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            side: const BorderSide(color: AppColors.darkNavy),
                          ),
                          icon: const Icon(Icons.photo_library_outlined, size: 19, color: AppColors.darkNavy),
                          label: const Text('🖼️ गैलरी से चुनें',
                              style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                          onPressed: _scanning ? null : () => _pickAndScan(ImageSource.gallery),
                        ),
                      ),
                    ],
                  ),
                  if (_scanning) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: 4),
                    const Text('AI बिल से दुकान, तारीख और सभी आइटम पढ़ रहा है...',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ],
                  if (_photoBytes != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(_photoBytes!, height: 130, width: double.infinity, fit: BoxFit.cover),
                    ),
                  ],
                  if (_ocrBanner != null) ...[
                    const SizedBox(height: 6),
                    Text(_ocrBanner!,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success)),
                  ],
                ],
              ),
            ),

          const SizedBox(height: 10),

          // 2. Smart Shop Match Banner
          if (!_isEdit) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _supplierId == '__NEW__' ? AppColors.warningLight : AppColors.successLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _supplierId == '__NEW__' ? AppColors.warning : AppColors.success),
              ),
              child: Row(
                children: [
                  Icon(
                    _supplierId == '__NEW__' ? Icons.add_business : Icons.verified,
                    color: _supplierId == '__NEW__' ? AppColors.warning : AppColors.success,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _supplierId == '__NEW__'
                          ? '🆕 नई दुकान का खाता बनेगा: $selectedSupplierName'
                          : '✅ पुरानी दुकान चुनी गई: $selectedSupplierName',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],

          // 3. Bill Header Details Table Card (Shop, Real Bill Date, Entry Date, Vehicle, Bill No)
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('1. बिल मुख्य जानकारी',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppColors.darkNavy)),
                const SizedBox(height: 10),
                if (!_isEdit) ...[
                  DropdownButtonFormField<String>(
                    value: (_supplierId == '__NEW__' ||
                            widget.suppliers.any((s) => s['id']?.toString() == _supplierId))
                        ? _supplierId
                        : '__NEW__',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'दुकान / पेट्रोल पंप *'),
                    items: [
                      ...widget.suppliers.map((s) => DropdownMenuItem(
                            value: s['id'].toString(),
                            child: Text(s['name']?.toString() ?? '-'),
                          )),
                      const DropdownMenuItem(
                        value: '__NEW__',
                        child: Text('➕ नई दुकान / पंप (ऑटो नया खाता बनेगा)',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ],
                    onChanged: (v) => setState(() => _supplierId = v ?? '__NEW__'),
                  ),
                  if (_supplierId == '__NEW__') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _newShopCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'नई दुकान / पंप का नाम *',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () async {
                          final initDt = DateTime.tryParse(_billDate) ?? DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: initDt.isAfter(DateTime.now()) ? DateTime.now() : initDt,
                            firstDate: DateTime(2022),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) {
                            setState(() => _billDate = DateFormat('yyyy-MM-dd').format(picked));
                          }
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: '📅 असली बिल तारीख',
                            prefixIcon: Icon(Icons.calendar_today, size: 16),
                          ),
                          child: Text(_billDate, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: '🗓️ एंट्री तारीख',
                          filled: true,
                          fillColor: AppColors.background,
                        ),
                        child: Text(_entryDate,
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (data.vehicles.isNotEmpty)
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: (_vehicleId != null && data.vehicles.any((v) => v.id == _vehicleId))
                              ? _vehicleId
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'गाड़ी / मशीन'),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('सामान्य')),
                            ...data.vehicles.map((v) =>
                                DropdownMenuItem(value: v.id, child: Text(v.name, overflow: TextOverflow.ellipsis))),
                          ],
                          onChanged: (v) => setState(() => _vehicleId = v),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _billNoCtrl,
                        decoration: const InputDecoration(labelText: 'बिल / पर्ची नं.'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 4. Auto-Math Mismatch Warning
          if (mismatch) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warningLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.warning),
              ),
              child: Text(
                '⚠️ आइटम्स का जोड़ ₹${_rowsSum.round()} और पर्ची का कुल ₹${_ocrScannedTotal!.round()} अलग है — कृपया नीचे टेबल में जांचें!',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.darkNavy),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // 5. EDITABLE BILL ITEMS TABLE
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.darkNavy, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: const BoxDecoration(
                    color: AppColors.darkNavy,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
                  ),
                  child: const Row(
                    children: [
                      Expanded(flex: 4, child: Text('सामान / विवरण', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                      Expanded(flex: 2, child: Text('मात्रा', textAlign: TextAlign.center, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                      Expanded(flex: 2, child: Text('रेट ₹', textAlign: TextAlign.center, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                      Expanded(flex: 2, child: Text('राशि ₹', textAlign: TextAlign.right, style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                      SizedBox(width: 28),
                    ],
                  ),
                ),
                ..._rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final r = entry.value;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(
                      color: idx.isEven ? Colors.white : AppColors.background,
                      border: const Border(top: BorderSide(color: AppColors.border, width: 0.7)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: TextField(
                            controller: r.nameCtrl,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            decoration: const InputDecoration(
                              hintText: 'सामान / डीज़ल',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: r.qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            onChanged: (_) => _recalcRow(r),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: r.rateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                            onChanged: (_) => _recalcRow(r),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: r.amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                            onChanged: (_) => _recalcGrandTotal(),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 28,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.close, size: 17, color: AppColors.danger),
                            onPressed: _rows.length <= 1
                                ? null
                                : () {
                                    setState(() {
                                      _rows[idx].dispose();
                                      _rows.removeAt(idx);
                                      _recalcGrandTotal();
                                    });
                                  },
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: const BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(10)),
                    border: Border(top: BorderSide(color: AppColors.darkNavy, width: 0.8)),
                  ),
                  child: Row(
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          foregroundColor: AppColors.darkNavy,
                        ),
                        icon: const Icon(Icons.add_circle_outline, size: 18),
                        label: const Text('नई लाइन जोड़ें', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                        onPressed: () => setState(() => _rows.add(_EditableBillRow())),
                      ),
                      const Spacer(),
                      const Text('कुल योग: ', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                      SizedBox(
                        width: 96,
                        child: TextField(
                          controller: _grandTotalCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                          decoration: const InputDecoration(
                            prefixText: '₹',
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 6. 3 Clear Payment Mode Buttons (No confusing toggle switch!)
          const Text('2. भुगतान की स्थिति चुनें',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppColors.darkNavy)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _payBtn('credit', '🔴 उधार', 'खाते में जुड़ेगा', AppColors.danger)),
              const SizedBox(width: 8),
              Expanded(child: _payBtn('cash', '💵 नकद', 'कैश दे दिया', AppColors.success)),
              const SizedBox(width: 8),
              Expanded(child: _payBtn('upi', '📱 UPI', 'ऑनलाइन दिया', AppColors.darkNavy)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _litresCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'डीज़ल लीटर (अगर डीज़ल है)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(labelText: 'नोट (वैकल्पिक)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.darkNavy,
              minimumSize: const Size(double.infinity, 54),
            ),
            icon: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check_circle_outline, size: 22),
            label: Text(
              _saving ? 'सेव हो रहा है...' : (_isEdit ? 'बदलाव सेव करें ✓' : 'बिल व टेबल सेव करें ✓'),
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
            onPressed: _saving ? null : () => _save(),
          ),
        ],
      ),
    );
  }

  Widget _payBtn(String mode, String title, String sub, Color accent) {
    final sel = _payStatus == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _payStatus = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: sel ? accent : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: sel ? accent : AppColors.border, width: sel ? 2 : 1),
        ),
        child: Column(
          children: [
            Text(title,
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    color: sel ? Colors.white : AppColors.darkNavy)),
            const SizedBox(height: 2),
            Text(sub,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white70 : AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
