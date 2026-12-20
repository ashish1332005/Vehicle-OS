import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/big_action_button.dart';
import '../../core/widgets/voice_search_field.dart';

/// Ultra-simple Credit Spare Parts Entry for Drivers:
/// - NO amount required
/// - Quick-tap common Hindi part buttons (zero typing!)
/// - Voice input support
/// - Optional Camera bill/part photo upload
class DriverSparePartsScreen extends StatefulWidget {
  const DriverSparePartsScreen({super.key});

  @override
  State<DriverSparePartsScreen> createState() => _DriverSparePartsScreenState();
}

class _DriverSparePartsScreenState extends State<DriverSparePartsScreen> {
  final _shopCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _picker = ImagePicker();
  String? _vehicleId;
  File? _photoFile;
  bool _saving = false;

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

  Future<void> _submit() async {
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
    final vehicles = context.watch<AppDataProvider>().vehicles;
    final lang = context.watch<AuthProvider>().language;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'उधार सामान की एंट्री',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
        ),
        const SizedBox(height: 4),
        const Text(
          'कीमत लिखना ज़रूरी नहीं। बटन दबाएं, बोलें या फोटो खींचकर सेव करें।',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),

        DropdownButtonFormField<String?>(
          value: _vehicleId,
          decoration: const InputDecoration(
            labelText: 'वाहन चुनें',
            prefixIcon: Icon(Icons.agriculture),
          ),
          items: [
            const DropdownMenuItem(value: null, child: Text('वाहन चुनें')),
            ...vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.registrationNo})'))),
          ],
          onChanged: (v) => setState(() => _vehicleId = v),
        ),
        const SizedBox(height: 14),

        TextField(
          controller: _shopCtrl,
          style: const TextStyle(fontSize: 17),
          decoration: const InputDecoration(
            labelText: 'दुकान का नाम *',
            prefixIcon: Icon(Icons.storefront),
          ),
        ),
        const SizedBox(height: 14),

        // Quick-Tap Common Parts (zero typing!)
        const Text('सामान चुनें (एक टैप):', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _quickParts.map((p) {
            return ActionChip(
              avatar: Icon(p.$2, size: 18, color: AppColors.primary),
              label: Text(p.$1, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              backgroundColor: AppColors.primaryLight,
              onPressed: () {
                final existing = _itemCtrl.text.trim();
                _itemCtrl.text = existing.isEmpty ? p.$1 : '$existing, ${p.$1}';
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 14),

        VoiceSearchField(
          controller: _itemCtrl,
          language: lang,
          hintText: 'या बोलकर सामान लिखें *',
        ),
        const SizedBox(height: 16),

        // Camera Bill / Part Photo Upload
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                icon: const Icon(Icons.camera_alt_outlined, color: AppColors.darkNavy, size: 24),
                label: const Text('फोटो खींचें', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                onPressed: () => _pickPhoto(ImageSource.camera),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                icon: const Icon(Icons.photo_library_outlined, color: AppColors.darkNavy, size: 24),
                label: const Text('गैलरी', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                onPressed: () => _pickPhoto(ImageSource.gallery),
              ),
            ),
          ],
        ),
        if (_photoFile != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.successLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.success),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle, color: AppColors.success),
                const SizedBox(width: 8),
                const Expanded(child: Text('फोटो जुड़ गई है!', style: TextStyle(fontWeight: FontWeight.w700))),
                IconButton(
                  icon: const Icon(Icons.close, color: AppColors.danger),
                  onPressed: () => setState(() => _photoFile = null),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),

        BigActionButton(
          label: 'सेव करें',
          icon: Icons.check_circle_outline,
          color: AppColors.primary,
          loading: _saving,
          height: 74,
          onPressed: _submit,
        ),
      ],
    );
  }
}
