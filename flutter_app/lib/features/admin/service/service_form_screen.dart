import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/vehicle_model.dart';

class ServiceFormScreen extends StatefulWidget {
  final VehicleModel vehicle;
  const ServiceFormScreen({super.key, required this.vehicle});

  @override
  State<ServiceFormScreen> createState() => _ServiceFormScreenState();
}

class _ServiceFormScreenState extends State<ServiceFormScreen> {
  String _serviceType = 'engine_oil';
  late final TextEditingController _dateCtrl;
  late final TextEditingController _hoursCtrl;
  final _costCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _dateCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
    _hoursCtrl = TextEditingController(text: widget.vehicle.currentHours.toString());
  }

  @override
  void dispose() {
    for (final c in [_dateCtrl, _hoursCtrl, _costCtrl, _vendorCtrl, _notesCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ApiClient.post('/vehicles/${widget.vehicle.id}/service-logs', body: {
        'date': _dateCtrl.text.trim(),
        'serviceType': _serviceType,
        'hoursAtService': double.tryParse(_hoursCtrl.text) ?? widget.vehicle.currentHours,
        'cost': double.tryParse(_costCtrl.text) ?? 0,
        'vendorName': _vendorCtrl.text.trim().isEmpty ? null : _vendorCtrl.text.trim(),
        'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        'addToExpenses': true,
      });
      final data = context.read<AppDataProvider>();
      await Future.wait([data.loadVehicles(), data.loadExpenses(), data.loadAlerts()]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('सर्विस लॉग सेव हो गया!'), backgroundColor: AppColors.success),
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
      appBar: AppBar(title: Text('सर्विस दर्ज करें — ${widget.vehicle.name}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            value: _serviceType,
            decoration: const InputDecoration(labelText: 'सर्विस प्रकार'),
            items: const [
              DropdownMenuItem(value: 'engine_oil', child: Text('Engine Oil Service')),
              DropdownMenuItem(value: 'transmission', child: Text('Transmission Service')),
              DropdownMenuItem(value: 'hydraulic', child: Text('Hydraulic Service')),
              DropdownMenuItem(value: 'general', child: Text('General Service')),
              DropdownMenuItem(value: 'tyre', child: Text('Tyre Work')),
            ],
            onChanged: (v) => setState(() => _serviceType = v ?? 'engine_oil'),
          ),
          const SizedBox(height: 12),
          TextFormField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'तारीख (YYYY-MM-DD)')),
          const SizedBox(height: 12),
          TextFormField(
            controller: _hoursCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'सर्विस के समय रीडिंग (Hours)'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _costCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'कुल खर्च (₹)'),
          ),
          const SizedBox(height: 12),
          TextFormField(controller: _vendorCtrl, decoration: const InputDecoration(labelText: 'सर्विस सेंटर / मैकेनिक')),
          const SizedBox(height: 12),
          TextFormField(controller: _notesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'नोट्स')),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'सेव हो रहा है...' : 'सर्विस सेव करें'),
          ),
        ],
      ),
    );
  }
}
