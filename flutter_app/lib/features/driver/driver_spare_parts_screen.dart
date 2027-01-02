import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/fuel_slip_ocr_service.dart';
import '../../core/services/location_service.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/big_action_button.dart';
import '../../core/widgets/voice_search_field.dart';
import '../../models/vehicle_model.dart';

/// Ultra-Simple 3-Tap Driver Tab 3:
/// Tap 1: Vehicle Number Chip (1410 | 2011 | 1857 | 7011)
/// Tap 2: Petrol Pump / Shop Card (मोनुजी द्विवेदी) or custom
/// Tap 3: Camera Auto-Scan (Offline ML Kit OCR fills Sale ₹, Litres L, Rate, Bill No!)
class DriverSparePartsScreen extends StatefulWidget {
  const DriverSparePartsScreen({super.key});

  @override
  State<DriverSparePartsScreen> createState() => _DriverSparePartsScreenState();
}

class _DriverSparePartsScreenState extends State<DriverSparePartsScreen> {
  String _mode = 'diesel'; // 'diesel' | 'parts'
  String? _vehicleId;
  String? _selectedSupplierId;
  String? _selectedSupplierName;
  bool _useCustomShop = false;
  bool _isCashPurchase = false; // Default: Udhaar (Pump/Shop Khata)

  final _amountCtrl = TextEditingController();
  final _litresCtrl = TextEditingController();
  final _rateCtrl = TextEditingController();
  final _billNoCtrl = TextEditingController();
  final _shopCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _picker = ImagePicker();

  File? _photoFile;
  Uint8List? _photoBytes;
  String? _photoName;
  String? _uploadedPhotoUrl;
  bool _scanningOcr = false;
  String? _ocrMessage;
  bool _ocrMatched = false;
  bool _saving = false;

  static const _quickParts = [
    ('ऑयल / तेल', Icons.water_drop_outlined),
    ('फिल्टर', Icons.filter_alt_outlined),
    ('पाइप', Icons.linear_scale),
    ('नट-बोल्ट', Icons.build_outlined),
    ('टायर', Icons.tire_repair),
    ('बैटरी', Icons.battery_charging_full),
    ('सर्विस', Icons.handyman_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _amountCtrl.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final data = context.read<AppDataProvider>();
      if (data.suppliers.isEmpty) {
        data.loadSuppliers().catchError((_) {});
      }
    });
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _amountCtrl.removeListener(_onChanged);
    _amountCtrl.dispose();
    _litresCtrl.dispose();
    _rateCtrl.dispose();
    _billNoCtrl.dispose();
    _shopCtrl.dispose();
    _itemCtrl.dispose();
    super.dispose();
  }

  String _shortVehicleLabel(VehicleModel v) {
    final reg = v.registrationNo.trim();
    final match = RegExp(r'(\d{4})\s*$').firstMatch(reg);
    if (match != null) return match.group(1)!;
    return v.name;
  }

  List<Map<String, dynamic>> _filteredSuppliers(List<Map<String, dynamic>> all) {
    if (all.isEmpty) return [];
    if (_mode == 'diesel') {
      final pumps = all.where((s) => s['type'] == 'diesel_pump').toList();
      return pumps.isNotEmpty ? pumps : all;
    } else {
      final shops = all.where((s) => s['type'] != 'diesel_pump').toList();
      return shops.isNotEmpty ? shops : all;
    }
  }

  Future<void> _pickAndScanSlip(ImageSource source) async {
    final auth = context.read<AuthProvider>();
    try {
      final picked = await _picker.pickImage(source: source, imageQuality: 78, maxWidth: 1440);
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      final file = kIsWeb ? null : File(picked.path);
      setState(() {
        _photoFile = file;
        _photoBytes = bytes;
        _photoName = picked.name.isNotEmpty ? picked.name : 'slip.jpg';
        _uploadedPhotoUrl = null;
        _scanningOcr = !kIsWeb;
        _ocrMessage = kIsWeb ? 'फोटो जुड़ गई है — कृपया विवरण जांचें' : null;
        _ocrMatched = false;
      });
      if (kIsWeb || file == null) return;

      final result = await FuelSlipOcrService.scanSmart(file, mode: _mode);
      if (!mounted) return;

      if (result.amount != null && result.amount! > 0) {
        _amountCtrl.text = result.amount!.toStringAsFixed(result.amount! % 1 == 0 ? 0 : 2);
      }
      if (result.litres != null && result.litres! > 0) {
        _litresCtrl.text = result.litres!.toStringAsFixed(2);
      }
      if (result.rate != null && result.rate! > 0) {
        _rateCtrl.text = result.rate!.toStringAsFixed(2);
      }
      if (result.billNo != null && result.billNo!.isNotEmpty) {
        _billNoCtrl.text = result.billNo!;
      }
      if (_mode == 'parts' && result.itemsSummary != null && result.itemsSummary!.isNotEmpty && _itemCtrl.text.trim().isEmpty) {
        _itemCtrl.text = result.itemsSummary!;
      }
      if (result.shopOrPumpName != null && result.shopOrPumpName!.isNotEmpty && _selectedSupplierId == null && _shopCtrl.text.trim().isEmpty) {
        // Match existing supplier by name if possible, else pre-fill custom shop name!
        final lower = result.shopOrPumpName!.toLowerCase();
        final allSup = context.read<AppDataProvider>().suppliers;
        final matched = allSup.where((s) {
          final sn = s['name']?.toString().toLowerCase() ?? '';
          return sn.isNotEmpty && (sn.contains(lower) || lower.contains(sn));
        }).toList();
        if (matched.isNotEmpty) {
          _useCustomShop = false;
          _selectedSupplierId = matched.first['id']?.toString();
          _selectedSupplierName = matched.first['name']?.toString();
        } else {
          _useCustomShop = true;
          _shopCtrl.text = result.shopOrPumpName!;
        }
      }

      if (result.hasAnyData) {
        final parts = <String>[];
        if (result.amount != null) parts.add('रकम ₹${_amountCtrl.text}');
        if (result.litres != null) parts.add('${_litresCtrl.text}L');
        if (result.billNo != null) parts.add('बिल #${result.billNo}');
        setState(() {
          _ocrMatched = true;
          _ocrMessage = '✅ पर्ची पढ़ ली गई — ${parts.join(' • ')} अपने आप भर गई';
        });
        await VoiceService.speak(
          'पर्ची पढ़ ली गई।${result.amount != null ? ' रकम ${result.amount!.round()} रुपये।' : ''} जांच कर सेव दबाएं।',
          language: auth.language,
        );
      } else {
        setState(() {
          _ocrMatched = false;
          _ocrMessage = 'फोटो सेव हो गई — नीचे रकम हाथ से लिखें';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _ocrMatched = false;
          _ocrMessage = 'फोटो सेव हो गई — नीचे रकम हाथ से लिखें';
        });
      }
    } finally {
      if (mounted) setState(() => _scanningOcr = false);
    }
  }

  Future<void> _submit({bool allowDuplicate = false}) async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();

    if (_vehicleId == null || _vehicleId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('पहले गाड़ी नंबर चुनें'), backgroundColor: AppColors.danger),
      );
      return;
    }

    final useSupplierId = !_useCustomShop && _selectedSupplierId != null && _selectedSupplierId!.isNotEmpty;
    final shopName = useSupplierId ? (_selectedSupplierName ?? '').trim() : _shopCtrl.text.trim();
    if (shopName.isEmpty) {
      await VoiceService.speak(
        _mode == 'diesel' ? 'कृपया पेट्रोल पंप चुनें या नाम लिखें।' : 'कृपया दुकान का नाम लिखें।',
        language: auth.language,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_mode == 'diesel' ? 'पेट्रोल पंप चुनना जरूरी है' : 'दुकान का नाम जरूरी है'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
      return;
    }

    final amt = double.tryParse(_amountCtrl.text.trim());
    final litres = double.tryParse(_litresCtrl.text.trim());
    final rate = double.tryParse(_rateCtrl.text.trim());
    final billNo = _billNoCtrl.text.trim();

    if (_mode == 'diesel' && (amt == null || amt <= 0)) {
      await VoiceService.speak('कृपया डीज़ल की राशि लिखें या पर्ची की फोटो लें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('डीज़ल की कुल राशि (₹) जरूरी है'), backgroundColor: AppColors.danger),
        );
      }
      return;
    }
    if (_mode == 'parts' && _itemCtrl.text.trim().isEmpty) {
      await VoiceService.speak('कृपया सामान या सर्विस का नाम लिखें या बोलें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('सामान / सर्विस का नाम जरूरी है'), backgroundColor: AppColors.danger),
        );
      }
      return;
    }

    setState(() => _saving = true);

    // Silently capture GPS in background so Petrol Pump location updates automatically (zero popup!)
    Map<String, double>? silentCoords;
    try {
      silentCoords = await LocationService.getCurrentCoords(requestPermission: false);
    } catch (_) {}

    // Upload bill photo ONCE and reuse URL if user confirms duplicate retry (Web & Mobile safe!)
    if (_photoBytes != null && (_uploadedPhotoUrl == null || _uploadedPhotoUrl!.isEmpty)) {
      try {
        final up = await ApiClient.uploadBytes(
          bytes: _photoBytes!,
          filename: _photoName ?? 'slip.jpg',
          entityType: 'credit_part',
          entityId: _vehicleId!,
          category: 'bill',
        );
        _uploadedPhotoUrl = (up['data'] as Map?)?['url']?.toString();
      } catch (_) {}
    }

    final hasBilledAmount = amt != null && amt > 0;
    final payload = <String, dynamic>{
      'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
      'vehicleId': _vehicleId,
      'driverId': auth.user?.driverId,
      'categoryKey': _mode == 'diesel' ? 'fuel' : 'spare_parts',
      'itemDescription': _mode == 'diesel' ? 'डीज़ल' : _itemCtrl.text.trim(),
      if (litres != null && litres > 0) 'fuelLitres': litres,
      if (rate != null && rate > 0) 'unitRate': rate,
      if (hasBilledAmount) 'billedAmount': amt,
      if (billNo.isNotEmpty) 'billNo': billNo,
      if (_uploadedPhotoUrl != null && _uploadedPhotoUrl!.isNotEmpty) 'billPhotoUrl': _uploadedPhotoUrl,
      if (silentCoords != null) 'lat': silentCoords['lat'],
      if (silentCoords != null) 'lng': silentCoords['lng'],
      'isCashPurchase': hasBilledAmount && _isCashPurchase,
      'paymentMode': 'cash',
      'allowDuplicate': allowDuplicate,
    };

    try {
      if (useSupplierId) {
        await ApiClient.post('/suppliers/$_selectedSupplierId/purchase', body: payload);
      } else {
        await ApiClient.post('/credit-parts', body: {
          ...payload,
          'shopName': shopName,
        });
      }

      _amountCtrl.clear();
      _litresCtrl.clear();
      _rateCtrl.clear();
      _billNoCtrl.clear();
      _itemCtrl.clear();
      if (_useCustomShop) _shopCtrl.clear();

      if (mounted) {
        setState(() {
          _photoFile = null;
          _uploadedPhotoUrl = null;
          _ocrMessage = null;
          _ocrMatched = false;
          _isCashPurchase = false;
        });
      }

      await Future.wait([
        data.loadCreditParts().catchError((_) {}),
        data.loadSuppliers().catchError((_) {}),
      ]);

      await VoiceService.speak(
        _mode == 'diesel'
            ? 'डीज़ल पर्ची सेव हो गई। पंप खाते में जुड़ गई।'
            : 'सामान बिल सेव हो गया। मालिक के खाते में जुड़ गया।',
        language: auth.language,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _mode == 'diesel'
                  ? 'डीज़ल पर्ची सेव हो गई ✅'
                  : 'सामान / सर्विस बिल सेव हो गया ✅',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } on ApiException catch (e) {
      if (e.statusCode == 409 && mounted) {
        setState(() => _saving = false);
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text('⚠️ यह पर्ची पहले से दर्ज है!'),
            content: Text(e.message),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द करें')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning, foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('फिर भी सेव करें'),
              ),
            ],
          ),
        );
        if (proceed == true) {
          await _submit(allowDuplicate: true);
        }
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: AppColors.danger),
        );
      }
    } catch (_) {
      await OfflineSyncService.enqueue('creditParts', {
        ...payload,
        'shopName': shopName,
        if (_selectedSupplierId != null && !_useCustomShop) 'supplierId': _selectedSupplierId,
        if (_photoFile != null && _uploadedPhotoUrl == null) 'localBillPhotoPath': _photoFile!.path,
      });
      _amountCtrl.clear();
      _litresCtrl.clear();
      _rateCtrl.clear();
      _billNoCtrl.clear();
      _itemCtrl.clear();
      if (mounted) {
        setState(() {
          _photoFile = null;
          _uploadedPhotoUrl = null;
          _ocrMessage = null;
          _ocrMatched = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('इंटरनेट नहीं है — पर्ची फोन में सेव हो गई, नेटवर्क पर सिंक होगी!'),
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

    if (_vehicleId == null && data.vehicles.isNotEmpty) {
      _vehicleId = data.vehicles.first.id;
    }

    final suppliers = _filteredSuppliers(data.suppliers);
    final enteredAmt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    final showPayToggle = _mode == 'diesel' || enteredAmt > 0;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Mode Tabs: ⛽ डीज़ल पर्ची | 🔧 पार्ट्स / सर्विस
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mode == 'diesel' ? AppColors.primary : AppColors.card,
                  foregroundColor: AppColors.darkNavy,
                  side: BorderSide(color: _mode == 'diesel' ? AppColors.darkNavy : AppColors.border, width: 1.5),
                  minimumSize: const Size(0, 52),
                ),
                icon: const Icon(Icons.local_gas_station, size: 22),
                label: const Text('डीज़ल पर्ची', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                onPressed: () => setState(() {
                  _mode = 'diesel';
                  _selectedSupplierId = null;
                  _selectedSupplierName = null;
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mode == 'parts' ? AppColors.primary : AppColors.card,
                  foregroundColor: AppColors.darkNavy,
                  side: BorderSide(color: _mode == 'parts' ? AppColors.darkNavy : AppColors.border, width: 1.5),
                  minimumSize: const Size(0, 52),
                ),
                icon: const Icon(Icons.build_outlined, size: 20),
                label: const Text('पार्ट्स / सर्विस', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                onPressed: () => setState(() {
                  _mode = 'parts';
                  _selectedSupplierId = null;
                  _selectedSupplierName = null;
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // TAP 1: 1-Tap Vehicle Number Chips (1410 | 2011 | 1857 | 7011)
        const Text('1. गाड़ी नंबर चुनें', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: data.vehicles.map((v) {
            final selected = _vehicleId == v.id;
            final shortLabel = _shortVehicleLabel(v);
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _vehicleId = v.id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: selected ? AppColors.darkNavy : AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? AppColors.darkNavy : AppColors.border,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      shortLabel,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: selected ? AppColors.primary : AppColors.darkNavy,
                      ),
                    ),
                    Text(
                      v.name,
                      style: TextStyle(
                        fontSize: 10,
                        color: selected ? Colors.white70 : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),

        // TAP 2: 1-Tap Petrol Pump / Shop Cards
        Text(
          _mode == 'diesel' ? '2. पेट्रोल पंप चुनें' : '2. दुकान चुनें',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        if (suppliers.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...suppliers.map((sup) {
                final id = sup['id']?.toString() ?? '';
                final name = sup['name']?.toString() ?? '';
                final selected = !_useCustomShop && _selectedSupplierId == id;
                return ChoiceChip(
                  avatar: Icon(
                    _mode == 'diesel' ? Icons.local_gas_station : Icons.storefront,
                    size: 18,
                    color: selected ? AppColors.primary : AppColors.darkNavy,
                  ),
                  label: Text(
                    name,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.darkNavy,
                    ),
                  ),
                  selected: selected,
                  selectedColor: AppColors.darkNavy,
                  backgroundColor: AppColors.primaryLight,
                  onSelected: (_) => setState(() {
                    _useCustomShop = false;
                    _selectedSupplierId = id;
                    _selectedSupplierName = name;
                  }),
                );
              }),
              ChoiceChip(
                avatar: Icon(Icons.add, size: 18, color: _useCustomShop ? Colors.white : AppColors.darkNavy),
                label: Text(
                  _mode == 'diesel' ? '+ अन्य पंप' : '+ अन्य दुकान',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _useCustomShop ? Colors.white : AppColors.darkNavy,
                  ),
                ),
                selected: _useCustomShop,
                selectedColor: AppColors.primaryDark,
                backgroundColor: AppColors.card,
                onSelected: (_) => setState(() {
                  _useCustomShop = true;
                  _selectedSupplierId = null;
                  _selectedSupplierName = null;
                }),
              ),
            ],
          ),
        ],
        if (_useCustomShop || suppliers.isEmpty) ...[
          const SizedBox(height: 10),
          VoiceSearchField(
            controller: _shopCtrl,
            language: lang,
            hintText: _mode == 'diesel' ? 'पंप का नाम बोलें या लिखें *' : 'दुकान का नाम बोलें या लिखें *',
            onChanged: (_) {},
          ),
        ],
        const SizedBox(height: 14),

        // TAP 3: Giant Camera Auto-Scan Button (Offline ML Kit OCR!)
        const Text('3. पर्ची की फोटो लें (रकम अपने आप भरेगी)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: SizedBox(
                height: 84,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.darkNavy,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: AppColors.darkNavy, width: 1.5),
                    ),
                  ),
                  icon: const Icon(Icons.document_scanner_rounded, size: 36),
                  label: const Text(
                    'पर्ची फोटो खींचें\n(Auto-Scan)',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, height: 1.2),
                  ),
                  onPressed: _scanningOcr ? null : () => _pickAndScanSlip(ImageSource.camera),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 1,
              child: SizedBox(
                height: 84,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: _scanningOcr ? null : () => _pickAndScanSlip(ImageSource.gallery),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.photo_library_outlined, size: 26),
                      SizedBox(height: 4),
                      Text('गैलरी', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),

        if (_scanningOcr) ...[
          const SizedBox(height: 10),
          const AppCard(
            color: AppColors.primaryLight,
            child: Row(
              children: [
                SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                SizedBox(width: 12),
                Text('पर्ची से रकम और लीटर पढ़ रहा है...', style: TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ],

        if (_ocrMessage != null) ...[
          const SizedBox(height: 10),
          AppCard(
            color: _ocrMatched ? AppColors.successLight : AppColors.warningLight,
            borderColor: _ocrMatched ? AppColors.success : AppColors.warning,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              _ocrMessage!,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: _ocrMatched ? AppColors.success : AppColors.darkNavy,
              ),
            ),
          ),
        ],

        if (_photoBytes != null) ...[
          const SizedBox(height: 10),
          Stack(
            alignment: Alignment.topRight,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(_photoBytes!, height: 140, width: double.infinity, fit: BoxFit.cover),
              ),
              IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => setState(() {
                  _photoFile = null;
                  _photoBytes = null;
                  _photoName = null;
                  _uploadedPhotoUrl = null;
                  _ocrMessage = null;
                  _ocrMatched = false;
                }),
              ),
            ],
          ),
        ],

        const SizedBox(height: 14),

        if (_mode == 'diesel') ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  decoration: const InputDecoration(
                    labelText: 'कुल राशि (₹) *',
                    prefixIcon: Icon(Icons.currency_rupee),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _litresCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(
                    labelText: 'लीटर (L)',
                    prefixIcon: Icon(Icons.water_drop_outlined),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'रेट (₹/L)',
                    prefixIcon: Icon(Icons.speed),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _billNoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'बिल नं.',
                    prefixIcon: Icon(Icons.receipt_long),
                  ),
                ),
              ),
            ],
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
          const SizedBox(height: 10),
          VoiceSearchField(
            controller: _itemCtrl,
            language: lang,
            hintText: 'कौन-सा सामान / सर्विस? बोलें या लिखें *',
            onChanged: (_) {},
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'बिल राशि (₹ — optional)',
                    prefixIcon: Icon(Icons.currency_rupee),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _billNoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'बिल नं.',
                    prefixIcon: Icon(Icons.receipt_long),
                  ),
                ),
              ),
            ],
          ),
        ],

        if (showPayToggle) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  selected: !_isCashPurchase,
                  selectedColor: AppColors.primary,
                  label: const Center(
                    child: Text('📒 उधार (खाता)', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                  onSelected: (_) => setState(() => _isCashPurchase = false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  selected: _isCashPurchase,
                  selectedColor: AppColors.darkNavy,
                  label: Center(
                    child: Text(
                      '💵 नकद दिया',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: _isCashPurchase ? AppColors.primary : AppColors.darkNavy,
                      ),
                    ),
                  ),
                  onSelected: (_) => setState(() => _isCashPurchase = true),
                ),
              ),
            ],
          ),
        ],

        const SizedBox(height: 18),
        BigActionButton(
          label: _mode == 'diesel' ? 'डीज़ल पर्ची सेव करें' : 'सामान / सर्विस सेव करें',
          icon: Icons.check_circle_rounded,
          color: AppColors.success,
          loading: _saving,
          onPressed: _submit,
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
