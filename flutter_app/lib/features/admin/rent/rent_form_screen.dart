import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/rent_model.dart';

class RentFormScreen extends StatefulWidget {
  final RentModel? rent;
  const RentFormScreen({super.key, this.rent});

  @override
  State<RentFormScreen> createState() => _RentFormScreenState();
}

class _RentFormScreenState extends State<RentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  String? _vehicleId;
  String? _partyId;
  String? _driverId;
  String _billingMode = 'per_hour';
  late final TextEditingController _dateCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _locCtrl;
  late final TextEditingController _notesCtrl;
  bool _saving = false;

  double get _total => (double.tryParse(_qtyCtrl.text) ?? 0) * (double.tryParse(_rateCtrl.text) ?? 0);

  @override
  void initState() {
    super.initState();
    final r = widget.rent;
    _vehicleId = r?.vehicleId;
    _partyId = r?.partyId;
    _driverId = r?.driverId;
    _billingMode = r?.billingMode ?? 'per_hour';
    _dateCtrl = TextEditingController(text: r?.date ?? DateFormat('yyyy-MM-dd').format(DateTime.now()));
    _qtyCtrl = TextEditingController(text: (r?.quantity ?? 1).toString());
    _rateCtrl = TextEditingController(text: (r?.rate ?? 1000).toString());
    _locCtrl = TextEditingController(text: r?.location ?? '');
    _notesCtrl = TextEditingController(text: r?.notes ?? '');
  }

  @override
  void dispose() {
    for (final c in [_dateCtrl, _qtyCtrl, _rateCtrl, _locCtrl, _notesCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _vehicleId == null || _partyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('कृपया वाहन और पार्टी चुनें')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final body = {
        'date': _dateCtrl.text.trim(),
        'vehicleId': _vehicleId,
        'partyId': _partyId,
        'driverId': _driverId,
        'billingMode': _billingMode,
        'quantity': double.tryParse(_qtyCtrl.text) ?? 1,
        'rate': double.tryParse(_rateCtrl.text) ?? 0,
        'location': _locCtrl.text.trim().isEmpty ? null : _locCtrl.text.trim(),
        'notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      };
      if (widget.rent == null) {
        await ApiClient.post('/rent', body: body);
      } else {
        await ApiClient.put('/rent/${widget.rent!.id}', body: body);
      }
      final data = context.read<AppDataProvider>();
      await Future.wait([data.loadRent(), data.loadDashboard(), data.loadParties()]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('किराया रिकॉर्ड सेव हो गया!'), backgroundColor: AppColors.success),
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
    return Scaffold(
      appBar: AppBar(title: Text(widget.rent == null ? 'नया किराया जोड़ें' : 'किराया संपादित करें')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              value: _vehicleId,
              decoration: const InputDecoration(labelText: 'वाहन चुनें (Vehicle) *'),
              items: data.vehicles
                  .map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.registrationNo})')))
                  .toList(),
              onChanged: (v) {
                setState(() => _vehicleId = v);
                final matches = data.vehicles.where((e) => e.id == v);
                final veh = matches.isEmpty ? null : matches.first;
                if (veh != null && widget.rent == null) {
                  _rateCtrl.text = (_billingMode == 'per_trip' ? veh.defaultTripRate : veh.defaultHourlyRate).toString();
                  setState(() {});
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _partyId,
              decoration: const InputDecoration(labelText: 'पार्टी / ग्राहक चुनें *'),
              items: data.parties
                  .map((p) => DropdownMenuItem(value: p.id, child: Text(p.displayLabel, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) => setState(() => _partyId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: _driverId,
              decoration: const InputDecoration(labelText: 'ड्राइवर (वैकल्पिक)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('-- कोई नहीं --')),
                ...data.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))),
              ],
              onChanged: (v) => setState(() => _driverId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _dateCtrl,
              decoration: const InputDecoration(labelText: 'तारीख (YYYY-MM-DD)'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _billingMode,
              decoration: const InputDecoration(labelText: 'किराया प्रकार (Rent Type)'),
              items: const [
                DropdownMenuItem(value: 'per_hour', child: Text('प्रति घंटा (Per Hour)')),
                DropdownMenuItem(value: 'per_trip', child: Text('प्रति फेरा (Per Trip)')),
              ],
              onChanged: (v) => setState(() => _billingMode = v ?? 'per_hour'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _billingMode == 'per_trip' ? 'कुल फेरे (Trips)' : 'कुल घंटे (Hours)',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _rateCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'रेट (₹)'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.successLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('कुल बिल राशि (Auto Total):', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text(
                    '₹${_total.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.success),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _locCtrl,
              decoration: const InputDecoration(labelText: 'साइट / लोकेशन'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'नोट्स / विवरण'),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'सेव हो रहा है...' : 'किराया सेव करें'),
            ),
          ],
        ),
      ),
    );
  }
}
