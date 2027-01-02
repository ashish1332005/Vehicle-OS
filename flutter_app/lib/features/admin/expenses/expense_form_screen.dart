import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/expense_model.dart';

class ExpenseFormScreen extends StatefulWidget {
  final ExpenseModel? expense;
  const ExpenseFormScreen({super.key, this.expense});

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _categoryKey;
  String? _vehicleId;
  late String _paymentMode;
  late final TextEditingController _dateCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _litresCtrl;
  late final TextEditingController _readingCtrl;
  late final TextEditingController _vendorCtrl;
  late final TextEditingController _descCtrl;
  final _picker = ImagePicker();
  Uint8List? _billPhotoBytes;
  String? _billPhotoName;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    _categoryKey = e?.categoryKey ?? 'fuel';
    _vehicleId = e?.vehicleId;
    _paymentMode = e?.paymentMode ?? 'cash';
    _dateCtrl = TextEditingController(text: e?.date ?? DateFormat('yyyy-MM-dd').format(DateTime.now()));
    _amountCtrl = TextEditingController(text: e != null ? e.amount.toString() : '');
    _litresCtrl = TextEditingController(text: e?.fuelLitres != null ? e!.fuelLitres.toString() : '');
    _readingCtrl = TextEditingController(text: e?.meterReadingHours != null ? e!.meterReadingHours.toString() : '');
    _vendorCtrl = TextEditingController(text: e?.vendorName ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
  }

  @override
  void dispose() {
    for (final c in [_dateCtrl, _amountCtrl, _litresCtrl, _readingCtrl, _vendorCtrl, _descCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final body = {
        'date': _dateCtrl.text.trim(),
        'categoryKey': _categoryKey,
        'vehicleId': _vehicleId,
        'amount': double.parse(_amountCtrl.text.trim()),
        'paymentMode': _paymentMode,
        'fuelLitres': _litresCtrl.text.trim().isEmpty ? null : double.tryParse(_litresCtrl.text.trim()),
        'meterReadingHours': _readingCtrl.text.trim().isEmpty ? null : double.tryParse(_readingCtrl.text.trim()),
        'vendorName': _vendorCtrl.text.trim().isEmpty ? null : _vendorCtrl.text.trim(),
        'description': _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
      };
      String? expId = widget.expense?.id;
      if (widget.expense == null) {
        final res = await ApiClient.post('/expenses', body: body);
        expId = (res['data'] as Map?)?['id']?.toString();
      } else {
        await ApiClient.put('/expenses/${widget.expense!.id}', body: body);
      }
      if (_billPhotoBytes != null && expId != null && expId.isNotEmpty) {
        try {
          await ApiClient.uploadBytes(
            bytes: _billPhotoBytes!,
            filename: _billPhotoName ?? 'expense_bill.jpg',
            entityType: 'expense',
            entityId: expId,
            category: 'bill',
            date: _dateCtrl.text.trim(),
          );
        } catch (_) {}
      }
      final data = context.read<AppDataProvider>();
      await Future.wait([data.loadExpenses(), data.loadDashboard()]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.expense == null ? 'खर्च सफलतापूर्वक सेव हो गया!' : 'खर्च अपडेट हो गया!'),
            backgroundColor: AppColors.success,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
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
    final isEdit = widget.expense != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'खर्च संपादित करें (Edit Expense)' : 'नया खर्च जोड़ें (Add Expense)')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Builder(builder: (_) {
              final catItems = data.expenseCategories.isNotEmpty
                  ? data.expenseCategories
                      .map((c) => DropdownMenuItem(
                            value: c['key'].toString(),
                            child: Text(c['nameHi']?.toString() ?? c['nameEn'].toString()),
                          ))
                      .toList()
                  : const [
                      DropdownMenuItem(value: 'fuel', child: Text('डीज़ल (Fuel)')),
                      DropdownMenuItem(value: 'repair', child: Text('रिपेयर')),
                      DropdownMenuItem(value: 'tyre', child: Text('टायर')),
                      DropdownMenuItem(value: 'oil_grease', child: Text('ऑयल व ग्रीस')),
                      DropdownMenuItem(value: 'toll', child: Text('टोल')),
                      DropdownMenuItem(value: 'driver_bhatta', child: Text('ड्राइवर भत्ता')),
                      DropdownMenuItem(value: 'other', child: Text('अन्य')),
                    ];
              final safeCat = catItems.any((e) => e.value == _categoryKey)
                  ? _categoryKey
                  : (catItems.isNotEmpty ? catItems.first.value : null);
              return DropdownButtonFormField<String>(
                value: safeCat,
                decoration: const InputDecoration(labelText: 'खर्च कैटेगरी *'),
                items: catItems,
                onChanged: (v) => setState(() => _categoryKey = v ?? 'fuel'),
              );
            }),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: (_vehicleId != null && data.vehicles.any((v) => v.id == _vehicleId)) ? _vehicleId : null,
              decoration: const InputDecoration(labelText: 'वाहन (वैकल्पिक)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('सामान्य खर्च')),
                ...data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.registrationNo})'))),
              ],
              onChanged: (v) => setState(() => _vehicleId = v),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'राशि (₹) *'),
                    validator: (v) =>
                        v == null || double.tryParse(v) == null || double.parse(v) <= 0 ? 'सही राशि डालें' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: const ['cash', 'bank', 'upi', 'credit'].contains(_paymentMode) ? _paymentMode : 'cash',
                    decoration: const InputDecoration(labelText: 'पेमेंट मोड'),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'bank', child: Text('Bank')),
                      DropdownMenuItem(value: 'upi', child: Text('UPI')),
                      DropdownMenuItem(value: 'credit', child: Text('उधार (Credit)')),
                    ],
                    onChanged: (v) => setState(() => _paymentMode = v ?? 'cash'),
                  ),
                ),
              ],
            ),
            if (_categoryKey == 'fuel') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _litresCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'डीज़ल (Litres)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _readingCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'मीटर रीडिंग (Hours)'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'तारीख (YYYY-MM-DD)')),
            const SizedBox(height: 12),
            TextFormField(controller: _vendorCtrl, decoration: const InputDecoration(labelText: 'दुकान / पेट्रोल पंप का नाम')),
            const SizedBox(height: 12),
            TextFormField(controller: _descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'विवरण / नोट्स')),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('बिल फोटो लें'),
                    onPressed: () async {
                      final p = await _picker.pickImage(source: ImageSource.camera, imageQuality: 75, maxWidth: 1280);
                      if (p != null) {
                        final bytes = await p.readAsBytes();
                        if (mounted) {
                          setState(() {
                            _billPhotoBytes = bytes;
                            _billPhotoName = p.name.isNotEmpty ? p.name : 'bill.jpg';
                          });
                        }
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('गैलरी'),
                    onPressed: () async {
                      final p = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 75, maxWidth: 1280);
                      if (p != null) {
                        final bytes = await p.readAsBytes();
                        if (mounted) {
                          setState(() {
                            _billPhotoBytes = bytes;
                            _billPhotoName = p.name.isNotEmpty ? p.name : 'bill.jpg';
                          });
                        }
                      }
                    },
                  ),
                ),
              ],
            ),
            if (_billPhotoBytes != null) ...[
              const SizedBox(height: 6),
              const Text('✓ बिल फोटो जुड़ गई (Save करने पर अपलोड होगी)',
                  style: TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 20),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'सेव हो रहा है...' : (isEdit ? 'बदलाव सेव करें' : 'खर्च सेव करें')),
            ),
          ],
        ),
      ),
    );
  }
}
