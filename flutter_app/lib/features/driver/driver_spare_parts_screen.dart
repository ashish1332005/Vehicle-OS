import 'package:flutter/material.dart';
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
/// NO amount required! Only Shop Name + Item Name (voice supported) + Vehicle.
class DriverSparePartsScreen extends StatefulWidget {
  const DriverSparePartsScreen({super.key});

  @override
  State<DriverSparePartsScreen> createState() => _DriverSparePartsScreenState();
}

class _DriverSparePartsScreenState extends State<DriverSparePartsScreen> {
  final _shopCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  String? _vehicleId;
  bool _saving = false;

  @override
  void dispose() {
    _shopCtrl.dispose();
    _itemCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = context.read<AuthProvider>();
    if (_shopCtrl.text.trim().isEmpty || _itemCtrl.text.trim().isEmpty) {
      await VoiceService.speak('कृपया दुकान और सामान का नाम लिखें या बोलें।', language: auth.language);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('दुकान और सामान का नाम जरूरी है'), backgroundColor: AppColors.danger),
      );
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
      await ApiClient.post('/credit-parts', body: payload);
      await context.read<AppDataProvider>().loadCreditParts();
      await VoiceService.speak('उधार सामान सेव हो गया है। मालिक को सूचना भेज दी गई।', language: auth.language);
      _shopCtrl.clear();
      _itemCtrl.clear();
      if (mounted) {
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
          'उधार स्पेयर पार्ट्स की एंट्री',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
        ),
        const SizedBox(height: 6),
        const Text(
          'कीमत (Amount) लिखना ज़रूरी नहीं है। सिर्फ़ दुकान और सामान का नाम लिखें या बोलें।',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 18),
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
        VoiceSearchField(
          controller: _itemCtrl,
          language: lang,
          hintText: 'सामान का नाम बोलें या लिखें *',
        ),
        const SizedBox(height: 24),
        BigActionButton(
          label: 'सेव करें (SUBMIT)',
          icon: Icons.send_rounded,
          color: AppColors.primary,
          loading: _saving,
          height: 68,
          onPressed: _submit,
        ),
      ],
    );
  }
}
