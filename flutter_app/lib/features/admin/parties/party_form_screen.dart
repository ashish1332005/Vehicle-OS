import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';

class PartyFormScreen extends StatefulWidget {
  const PartyFormScreen({super.key});

  @override
  State<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends State<PartyFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _fatherCtrl = TextEditingController();
  final _casteCtrl = TextEditingController();
  final _villageCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _openingCtrl = TextEditingController(text: '0');
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_nameCtrl, _fatherCtrl, _casteCtrl, _villageCtrl, _mobileCtrl, _openingCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ApiClient.post('/parties', body: {
        'name': _nameCtrl.text.trim(),
        'fatherName': _fatherCtrl.text.trim().isEmpty ? null : _fatherCtrl.text.trim(),
        'caste': _casteCtrl.text.trim().isEmpty ? null : _casteCtrl.text.trim(),
        'village': _villageCtrl.text.trim().isEmpty ? null : _villageCtrl.text.trim(),
        'mobile': _mobileCtrl.text.trim().isEmpty ? null : _mobileCtrl.text.trim(),
        'openingBalance': double.tryParse(_openingCtrl.text) ?? 0,
      });
      await context.read<AppDataProvider>().loadParties();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('पार्टी सेव हो गई!'), backgroundColor: AppColors.success),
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
    return Scaffold(
      appBar: AppBar(title: const Text('नई पार्टी जोड़ें')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'ग्राहक का नाम *'),
              validator: (v) => v == null || v.trim().isEmpty ? 'नाम जरूरी है' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _fatherCtrl, decoration: const InputDecoration(labelText: 'पिता का नाम (पहचान हेतु)')),
            const SizedBox(height: 12),
            TextFormField(controller: _casteCtrl, decoration: const InputDecoration(labelText: 'जाति (Caste)')),
            const SizedBox(height: 12),
            TextFormField(controller: _villageCtrl, decoration: const InputDecoration(labelText: 'गाँव (Village)')),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mobileCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'मोबाइल नंबर'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _openingCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'पुरानी बाकी राशि (Opening Balance ₹)'),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'सेव हो रहा है...' : 'पार्टी सेव करें'),
            ),
          ],
        ),
      ),
    );
  }
}
