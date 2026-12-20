import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';

class DriverFormScreen extends StatefulWidget {
  const DriverFormScreen({super.key});

  @override
  State<DriverFormScreen> createState() => _DriverFormScreenState();
}

class _DriverFormScreenState extends State<DriverFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _salaryCtrl = TextEditingController();
  final _licCtrl = TextEditingController();
  final _licExpCtrl = TextEditingController();
  String _salaryType = 'fixed_monthly';
  String? _vehicleId;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_nameCtrl, _mobileCtrl, _salaryCtrl, _licCtrl, _licExpCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ApiClient.post('/drivers', body: {
        'name': _nameCtrl.text.trim(),
        'mobile': _mobileCtrl.text.trim().isEmpty ? null : _mobileCtrl.text.trim(),
        'salaryType': _salaryType,
        'salaryAmount': double.tryParse(_salaryCtrl.text) ?? 0,
        'licenseNo': _licCtrl.text.trim().isEmpty ? null : _licCtrl.text.trim(),
        'licenseExpiry': _licExpCtrl.text.trim().isEmpty ? null : _licExpCtrl.text.trim(),
        'assignedVehicleId': _vehicleId,
      });
      await context.read<AppDataProvider>().loadDrivers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ड्राइवर जुड़ गया!'), backgroundColor: AppColors.success),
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
    final vehicles = context.watch<AppDataProvider>().vehicles;
    return Scaffold(
      appBar: AppBar(title: const Text('नया ड्राइवर जोड़ें')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'ड्राइवर का नाम *'),
              validator: (v) => v == null || v.trim().isEmpty ? 'नाम जरूरी है' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mobileCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'मोबाइल नंबर'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _salaryType,
              decoration: const InputDecoration(labelText: 'सैलरी प्रकार'),
              items: const [
                DropdownMenuItem(value: 'fixed_monthly', child: Text('Fixed Monthly (मासिक)')),
                DropdownMenuItem(value: 'daily_rate', child: Text('Daily Rate (दिहाड़ी)')),
              ],
              onChanged: (v) => setState(() => _salaryType = v ?? 'fixed_monthly'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _salaryCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'सैलरी राशि (₹) *'),
              validator: (v) => v == null || double.tryParse(v) == null ? 'सही राशि डालें' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: _vehicleId,
              decoration: const InputDecoration(labelText: 'निर्धारित वाहन (Assigned Vehicle)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('-- बाद में चुनें --')),
                ...vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))),
              ],
              onChanged: (v) => setState(() => _vehicleId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _licCtrl, decoration: const InputDecoration(labelText: 'ड्राइविंग लाइसेंस नंबर')),
            const SizedBox(height: 12),
            TextFormField(controller: _licExpCtrl, decoration: const InputDecoration(labelText: 'लाइसेंस एक्सपायरी (YYYY-MM-DD)')),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'सेव हो रहा है...' : 'ड्राइवर सेव करें'),
            ),
          ],
        ),
      ),
    );
  }
}
