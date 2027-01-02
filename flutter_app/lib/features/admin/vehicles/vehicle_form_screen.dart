import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/vehicle_model.dart';

class VehicleFormScreen extends StatefulWidget {
  final VehicleModel? vehicle;
  const VehicleFormScreen({super.key, this.vehicle});

  @override
  State<VehicleFormScreen> createState() => _VehicleFormScreenState();
}

class _VehicleFormScreenState extends State<VehicleFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _regCtrl;
  late final TextEditingController _hoursCtrl;
  late final TextEditingController _kmCtrl;
  late final TextEditingController _hourRateCtrl;
  late final TextEditingController _breakerRateCtrl;
  late final TextEditingController _tripRateCtrl;
  late final TextEditingController _oilIntervalCtrl;
  late final TextEditingController _transIntervalCtrl;
  late final TextEditingController _lastOilCtrl;
  late final TextEditingController _lastTransCtrl;
  late final TextEditingController _fuelPerHrCtrl;
  late final TextEditingController _insCtrl;
  late final TextEditingController _fitCtrl;
  late final TextEditingController _permitCtrl;
  late final TextEditingController _pucCtrl;
  String _type = 'jcb';
  String _trackingMode = 'hours';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final v = widget.vehicle;
    _nameCtrl = TextEditingController(text: v?.name ?? '');
    _regCtrl = TextEditingController(text: v?.registrationNo ?? '');
    _hoursCtrl = TextEditingController(text: (v?.currentHours ?? 0).toString());
    _kmCtrl = TextEditingController(text: (v?.currentKm ?? 0).toString());
    _hourRateCtrl = TextEditingController(text: (v?.defaultHourlyRate ?? 1000).toString());
    _breakerRateCtrl = TextEditingController(text: (v?.defaultBreakerRate ?? 0).toString());
    _tripRateCtrl = TextEditingController(text: (v?.defaultTripRate ?? 0).toString());
    _oilIntervalCtrl = TextEditingController(text: (v?.engineOilIntervalHours ?? 500).toString());
    _transIntervalCtrl = TextEditingController(text: (v?.transmissionIntervalHours ?? 1000).toString());
    _lastOilCtrl = TextEditingController(text: (v?.lastEngineOilServiceHours ?? v?.currentHours ?? 0).toString());
    _lastTransCtrl = TextEditingController(text: (v?.lastTransmissionServiceHours ?? v?.currentHours ?? 0).toString());
    _fuelPerHrCtrl = TextEditingController(text: (v?.expectedFuelPerHour ?? 4.5).toString());
    _insCtrl = TextEditingController(text: v?.insuranceExpiry ?? '');
    _fitCtrl = TextEditingController(text: v?.fitnessExpiry ?? '');
    _permitCtrl = TextEditingController(text: v?.permitExpiry ?? '');
    _pucCtrl = TextEditingController(text: v?.pucExpiry ?? '');
    if (v != null) {
      _type = v.type;
      _trackingMode = v.trackingMode;
    }
  }

  @override
  void dispose() {
    for (final c in [_nameCtrl, _regCtrl, _hoursCtrl, _kmCtrl, _hourRateCtrl, _breakerRateCtrl, _tripRateCtrl, _oilIntervalCtrl, _transIntervalCtrl, _lastOilCtrl, _lastTransCtrl, _fuelPerHrCtrl, _insCtrl, _fitCtrl, _permitCtrl, _pucCtrl]) {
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
        'registrationNo': _regCtrl.text.trim().toUpperCase(),
        'type': _type,
        'trackingMode': _trackingMode,
        'currentHours': double.tryParse(_hoursCtrl.text) ?? 0,
        'currentKm': double.tryParse(_kmCtrl.text) ?? 0,
        'defaultHourlyRate': double.tryParse(_hourRateCtrl.text) ?? 0,
        'defaultBreakerRate': double.tryParse(_breakerRateCtrl.text) ?? 0,
        'defaultTripRate': double.tryParse(_tripRateCtrl.text) ?? 0,
        'engineOilIntervalHours': double.tryParse(_oilIntervalCtrl.text) ?? 500,
        'transmissionIntervalHours': double.tryParse(_transIntervalCtrl.text) ?? 1000,
        'lastEngineOilServiceHours': double.tryParse(_lastOilCtrl.text) ?? 0,
        'lastTransmissionServiceHours': double.tryParse(_lastTransCtrl.text) ?? 0,
        if ((double.tryParse(_fuelPerHrCtrl.text) ?? 0) > 0)
          'expectedFuelPerHour': double.parse(_fuelPerHrCtrl.text),
        'insuranceExpiry': _insCtrl.text.trim().isEmpty ? null : _insCtrl.text.trim(),
        'fitnessExpiry': _fitCtrl.text.trim().isEmpty ? null : _fitCtrl.text.trim(),
        'permitExpiry': _permitCtrl.text.trim().isEmpty ? null : _permitCtrl.text.trim(),
        'pucExpiry': _pucCtrl.text.trim().isEmpty ? null : _pucCtrl.text.trim(),
      };
      if (widget.vehicle == null) {
        await ApiClient.post('/vehicles', body: body);
      } else {
        await ApiClient.put('/vehicles/${widget.vehicle!.id}', body: body);
      }
      await context.read<AppDataProvider>().loadVehicles();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('वाहन सफलतापूर्वक सेव हुआ!'), backgroundColor: AppColors.success),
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
    final isEdit = widget.vehicle != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'वाहन संपादित करें' : 'नया वाहन जोड़ें')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'वाहन नाम (उदा. JCB 3DX #1) *'),
              validator: (v) => v == null || v.trim().isEmpty ? 'नाम जरूरी है' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _regCtrl,
              decoration: const InputDecoration(labelText: 'रजिस्ट्रेशन नंबर (उदा. GJ-03-AB-1234) *'),
              validator: (v) => v == null || v.trim().length < 3 ? 'नंबर जरूरी है' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _type,
                    decoration: const InputDecoration(labelText: 'वाहन प्रकार'),
                    items: const [
                      DropdownMenuItem(value: 'jcb', child: Text('JCB')),
                      DropdownMenuItem(value: 'tractor', child: Text('Tractor')),
                      DropdownMenuItem(value: 'dumper', child: Text('Dumper')),
                      DropdownMenuItem(value: 'trolley', child: Text('Trolley')),
                      DropdownMenuItem(value: 'other', child: Text('Other')),
                    ],
                    onChanged: (v) => setState(() => _type = v ?? 'jcb'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _trackingMode,
                    decoration: const InputDecoration(labelText: 'ट्रैकिंग मोड'),
                    items: const [
                      DropdownMenuItem(value: 'hours', child: Text('Hours Only')),
                      DropdownMenuItem(value: 'km', child: Text('KM Only')),
                      DropdownMenuItem(value: 'both', child: Text('Hours + KM')),
                    ],
                    onChanged: (v) => setState(() => _trackingMode = v ?? 'hours'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _hoursCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'शुरुआती घंटे (Hours)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _kmCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'शुरुआती KM'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _hourRateCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'JCB रेट / घंटा (₹)'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _breakerRateCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'ब्रेकर रेट / घंटा (₹)'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _tripRateCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'रेट / फेरा (Trip ₹)'),
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (_) {
                final hr = double.tryParse(_hourRateCtrl.text.trim()) ?? 0;
                if (hr <= 0) return const SizedBox.shrink();
                int calc(int m) => ((m * hr) / 60).round();
                return Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.primaryDark),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'लाइव रेट कैलकुलेटर (60 मिनट अनुसार — ₹${hr.toStringAsFixed(0)}/घंटा)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.darkNavy),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text('1 मि = ₹${(hr / 60).toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          Text('15 मि = ₹${calc(15)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('30 मि = ₹${calc(30)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('1 घं = ₹${calc(60)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text('8 घं 35 मि = ₹${calc(515)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.success)),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            TextFormField(
              controller: _oilIntervalCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'इंजन ऑयल सर्विस इंटरवल (जैसे 500 hrs)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _transIntervalCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'ट्रांसमिशन इंटरवल (1000h)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _fuelPerHrCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'डीज़ल औसत (L / घंटा)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _lastOilCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'आखिरी इंजन सर्विस (hrs)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _lastTransCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'आखिरी ट्रांसमिशन (hrs)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('दस्तावेज़ एक्सपायरी (YYYY-MM-DD)', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TextFormField(
              controller: _insCtrl,
              decoration: const InputDecoration(labelText: 'Insurance Expiry'),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _fitCtrl,
              decoration: const InputDecoration(labelText: 'Fitness Expiry'),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _permitCtrl,
              decoration: const InputDecoration(labelText: 'Permit Expiry'),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _pucCtrl,
              decoration: const InputDecoration(labelText: 'PUC Expiry'),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'सेव हो रहा है...' : 'वाहन सेव करें'),
            ),
          ],
        ),
      ),
    );
  }
}
