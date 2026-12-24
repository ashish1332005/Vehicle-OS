import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/party_model.dart';

class PartyFormScreen extends StatefulWidget {
  final PartyModel? party;
  const PartyFormScreen({super.key, this.party});

  @override
  State<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends State<PartyFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _fatherCtrl;
  late final TextEditingController _casteCtrl;
  late final TextEditingController _villageCtrl;
  late final TextEditingController _mobileCtrl;
  late final TextEditingController _openingCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.party;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _fatherCtrl = TextEditingController(text: p?.fatherName ?? '');
    _casteCtrl = TextEditingController(text: p?.caste ?? '');
    _villageCtrl = TextEditingController(text: p?.village ?? '');
    _mobileCtrl = TextEditingController(text: p?.mobile ?? '');
    _openingCtrl = TextEditingController(text: (p?.openingBalance ?? 0).toString());
  }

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
      final body = {
        'name': _nameCtrl.text.trim(),
        'fatherName': _fatherCtrl.text.trim().isEmpty ? null : _fatherCtrl.text.trim(),
        'caste': _casteCtrl.text.trim().isEmpty ? null : _casteCtrl.text.trim(),
        'village': _villageCtrl.text.trim().isEmpty ? null : _villageCtrl.text.trim(),
        'mobile': _mobileCtrl.text.trim().isEmpty ? null : _mobileCtrl.text.trim(),
        'openingBalance': double.tryParse(_openingCtrl.text) ?? 0,
      };
      if (widget.party == null) {
        await ApiClient.post('/parties', body: body);
      } else {
        await ApiClient.put('/parties/${widget.party!.id}', body: body);
      }
      await context.read<AppDataProvider>().loadParties();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.party == null ? 'पार्टी सेव हो गई!' : 'पार्टी अपडेट हो गई!'),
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
    final isEdit = widget.party != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'पार्टी संपादित करें' : 'नई पार्टी जोड़ें')),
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
              child: Text(_saving ? 'सेव हो रहा है...' : (isEdit ? 'अपडेट करें' : 'पार्टी सेव करें')),
            ),
          ],
        ),
      ),
    );
  }
}
