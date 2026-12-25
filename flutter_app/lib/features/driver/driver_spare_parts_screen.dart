import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/big_action_button.dart';
import '../../core/widgets/voice_search_field.dart';

/// Ultra-simple Driver Tab 3:
/// Mode 1: ⛽ डीज़ल / सर्विस बिल (Direct Expense with ₹ + Litres + Bill Photo -> goes straight to Admin P&L & Cashbook!)
/// Mode 2: 🔧 उधार सामान (Credit Spare Part without bill amount -> Admin confirms later)
class DriverSparePartsScreen extends StatefulWidget {
  const DriverSparePartsScreen({super.key});

  @override
  State<DriverSparePartsScreen> createState() => _DriverSparePartsScreenState();
}

class _DriverSparePartsScreenState extends State<DriverSparePartsScreen> {
  String _mode = 'expense'; // 'expense' (Diesel/Service) or 'credit' (Udhar Part)
  String _categoryKey = 'diesel';
  String _paymentMode = 'cash';
  final _amountCtrl = TextEditingController();
  final _litresCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _shopCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _picker = ImagePicker();
  String? _vehicleId;
  File? _photoFile;
  bool _saving = false;

  static const _expenseCats = [
    ('diesel', 'डीज़ल / पेट्रोल', Icons.local_gas_station),
    ('engine_oil', 'सर्विस / ऑयल', Icons.oil_barrel_outlined),
    ('repair', 'मरम्मत', Icons.build_outlined),
    ('tyre', 'टायर', Icons.tire_repair),
    ('other', 'अन्य खर्च', Icons.receipt_long_outlined),
  ];

  static const _quickParts = [
    ('ऑयल / तेल', Icons.water_drop_outlined),
    ('फिल्टर', Icons.filter_alt_outlined),
    ('पाइप', Icons.linear_scale),
    ('नट-बोल्ट', Icons.build_outlined),
    ('टायर', Icons.tire_repair),
    ('बैटरी', Icons.battery_charging_full),
  ];

  @override
  void dispose() {
    _amountCtrl.dispose();
    _litresCtrl.dispose();
    _noteCtrl.dispose();
    _shopCtrl.dispose();
    _itemCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(source: source, imageQuality: 70, maxWidth: 1280);
      if (picked != null && mounted) {
        setState(() => _photoFile = File(picked.path));
      }
    } catch (_) {}
  }

  Future<void> _submitExpense() async {
    final auth = context.read<AuthProvider>();
    final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amt <= 0) {
      await VoiceService.speak('कृपया खर्च की राशि लिखें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('राशि (₹) लिखना जरूरी है'), backgroundColor: AppColors.danger),
        );
      }
      return;
    }

    setState(() => _saving = true);
    final litres = double.tryParse(_litresCtrl.text.trim());
    final payload = {
      'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
      'categoryKey': _categoryKey,
      'vehicleId': _vehicleId,
      'driverId': auth.user?.driverId,
      'amount': amt,
      'paymentMode': _paymentMode,
      if (_categoryKey == 'diesel' && litres != null && litres > 0) 'fuelLitres': litres,
      if (_noteCtrl.text.trim().isNotEmpty) 'description': _noteCtrl.text.trim(),
    };

    try {
      final res = await ApiClient.post('/expenses', body: payload);
      final createdId = (res['data'] as Map?)?['id']?.toString();
      if (_photoFile != null && createdId != null && createdId.isNotEmpty) {
        try {
          await ApiClient.uploadFile(
            file: _photoFile!,
            entityType: 'expense',
            entityId: createdId,
            category: 'bill',
          );
        } catch (_) {}
      }
      await VoiceService.speak('खर्च बिल सेव हो गया है। मालिक के हिसाब में जुड़ गया।', language: auth.language);
      _amountCtrl.clear();
      _litresCtrl.clear();
      _noteCtrl.clear();
      if (mounted) {
        setState(() => _photoFile = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('बिल सेव हो गया! एडमिन के खर्च व हिसाब में जुड़ गया ✓'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (_) {
      await OfflineSyncService.enqueue('expenses', payload);
      _amountCtrl.clear();
      _litresCtrl.clear();
      _noteCtrl.clear();
      if (mounted) {
        setState(() => _photoFile = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ऑफलाइन सेव हो गया — नेटवर्क आते ही सिंक होगा!'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitCreditPart() async {
    final auth = context.read<AuthProvider>();
    if (_shopCtrl.text.trim().isEmpty || _itemCtrl.text.trim().isEmpty) {
      await VoiceService.speak('कृपया दुकान और सामान का नाम लिखें या बोलें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('दुकान और सामान का नाम जरूरी है'), backgroundColor: AppColors.danger),
        );
      }
      return;
    }

    setState(() => _saving = true);
    final payload = {
      'shopName': _shopCtrl.text.trim(),
      'itemDescription': _itemCtrl.text.trim(),
      'vehicleId': _vehicleId,
      'driverId': auth.user?.driverId,
    };

    try {
      final res = await ApiClient.post('/credit-parts', body: payload);
      final createdId = (res['data'] as Map?)?['id']?.toString();
      if (_photoFile != null && createdId != null && createdId.isNotEmpty) {
        try {
          await ApiClient.uploadFile(
            file: _photoFile!,
            entityType: 'credit_part',
            entityId: createdId,
            category: 'bill',
          );
        } catch (_) {}
      }
      await context.read<AppDataProvider>().loadCreditParts();
      await VoiceService.speak('उधार सामान सेव हो गया है। मालिक को सूचना भेज दी गई।', language: auth.language);
      _shopCtrl.clear();
      _itemCtrl.clear();
      if (mounted) {
        setState(() => _photoFile = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('सेव हो गया! मालिक बिल आने पर अमाउंट डालेंगे।'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (_) {
      await OfflineSyncService.enqueue('creditParts', payload);
      _shopCtrl.clear();
      _itemCtrl.clear();
      if (mounted) {
        setState(() => _photoFile = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ऑफलाइन सेव हो गया — नेटवर्क आते ही सिंक होगा!'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final lang = context.watch<AuthProvider>().language;
    final s = context.watch<AuthProvider>().strings;
    if (_vehicleId == null && data.vehicles.isNotEmpty) {
      _vehicleId = data.vehicles.first.id;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 2 Simple Giant Mode Toggle Buttons
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mode == 'expense' ? AppColors.primary : AppColors.card,
                  foregroundColor: AppColors.darkNavy,
                  side: BorderSide(color: _mode == 'expense' ? AppColors.darkNavy : AppColors.border),
                  minimumSize: const Size(0, 50),
                ),
                icon: const Icon(Icons.local_gas_station, size: 20),
                label: const Text('डीज़ल / सर्विस', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                onPressed: () => setState(() => _mode = 'expense'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mode == 'credit' ? AppColors.primary : AppColors.card,
                  foregroundColor: AppColors.darkNavy,
                  side: BorderSide(color: _mode == 'credit' ? AppColors.darkNavy : AppColors.border),
                  minimumSize: const Size(0, 50),
                ),
                icon: const Icon(Icons.build_outlined, size: 20),
                label: const Text('उधार सामान', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                onPressed: () => setState(() => _mode = 'credit'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Vehicle Selector (shared by both modes)
        DropdownButtonFormField<String?>(
          value: _vehicleId,
          decoration: const InputDecoration(
            labelText: 'गाड़ी / मशीन चुनें',
            prefixIcon: Icon(Icons.agriculture),
          ),
          items: data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))).toList(),
          onChanged: (v) => setState(() => _vehicleId = v),
        ),
        const SizedBox(height: 14),

        if (_mode == 'expense') ...[
          const Text('किस चीज़ का खर्च है?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _expenseCats.map((c) {
              final sel = _categoryKey == c.$1;
              return ChoiceChip(
                selected: sel,
                selectedColor: AppColors.darkNavy,
                avatar: Icon(c.$3, size: 18, color: sel ? AppColors.primary : AppColors.darkNavy),
                label: Text(
                  c.$2,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : AppColors.text,
                  ),
                ),
                onSelected: (_) => setState(() => _categoryKey = c.$1),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(
                    labelText: 'कुल राशि (₹) *',
                    prefixIcon: Icon(Icons.currency_rupee),
                  ),
                ),
              ),
              if (_categoryKey == 'diesel') ...[
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _litresCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(
                      labelText: 'लीटर (Optional)',
                      prefixIcon: Icon(Icons.water_drop_outlined),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  selected: _paymentMode == 'cash',
                  selectedColor: AppColors.primary,
                  label: const Center(child: Text('💵 कैश दिया', style: TextStyle(fontWeight: FontWeight.w800))),
                  onSelected: (_) => setState(() => _paymentMode = 'cash'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  selected: _paymentMode == 'upi',
                  selectedColor: AppColors.darkNavy,
                  label: Center(
                    child: Text(
                      '📱 ऑनलाइन / UPI',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: _paymentMode == 'upi' ? AppColors.primary : AppColors.text,
                      ),
                    ),
                  ),
                  onSelected: (_) => setState(() => _paymentMode = 'upi'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'पंप / दुकान या विवरण (optional)',
              prefixIcon: Icon(Icons.notes),
            ),
          ),
        ] else ...[
          const Text('जल्दी चुनें (टच करें):', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickParts.map((item) {
              return ActionChip(
                avatar: Icon(item.$2, size: 18, color: AppColors.darkNavy),
                label: Text(item.$1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                backgroundColor: AppColors.card,
                side: const BorderSide(color: AppColors.border),
                onPressed: () {
                  final cur = _itemCtrl.text.trim();
                  _itemCtrl.text = cur.isEmpty ? item.$1 : '$cur, ${item.$1}';
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          VoiceSearchField(
            controller: _shopCtrl,
            language: lang,
            hintText: 'दुकान का नाम बोलें या लिखें *',
            onChanged: (_) {},
          ),
          const SizedBox(height: 12),
          VoiceSearchField(
            controller: _itemCtrl,
            language: lang,
            hintText: 'कौन-सा सामान लिया? बोलें या लिखें *',
            onChanged: (_) {},
          ),
        ],

        const SizedBox(height: 14),
        // Bill Photo Upload (shared)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                icon: const Icon(Icons.camera_alt_outlined, size: 22),
                label: const Text('बिल फोटो खींचें', style: TextStyle(fontWeight: FontWeight.w700)),
                onPressed: () => _pickPhoto(ImageSource.camera),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                icon: const Icon(Icons.photo_library_outlined, size: 22),
                label: const Text('गैलरी से चुनें', style: TextStyle(fontWeight: FontWeight.w700)),
                onPressed: () => _pickPhoto(ImageSource.gallery),
              ),
            ),
          ],
        ),
        if (_photoFile != null) ...[
          const SizedBox(height: 10),
          Stack(
            alignment: Alignment.topRight,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(_photoFile!, height: 150, width: double.infinity, fit: BoxFit.cover),
              ),
              IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => setState(() => _photoFile = null),
              ),
            ],
          ),
        ],

        const SizedBox(height: 18),
        BigActionButton(
          label: _mode == 'expense' ? 'डीज़ल / सर्विस बिल सेव करें' : 'उधार सामान सेव करें',
          icon: Icons.check_circle_rounded,
          color: AppColors.success,
          loading: _saving,
          onPressed: _mode == 'expense' ? _submitExpense : _submitCreditPart,
        ),
      ],
    );
  }
}
