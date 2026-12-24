import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/rent_model.dart';

class _RentLineItem {
  String itemType;
  final TextEditingController qtyCtrl;
  final TextEditingController rateCtrl;

  _RentLineItem({
    required this.itemType,
    String qty = '1',
    String rate = '0',
  })  : qtyCtrl = TextEditingController(text: qty),
        rateCtrl = TextEditingController(text: rate);

  double get amount => (double.tryParse(qtyCtrl.text) ?? 0) * (double.tryParse(rateCtrl.text) ?? 0);

  void dispose() {
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }
}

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
  late final TextEditingController _dateCtrl;
  late final TextEditingController _locCtrl;
  late final TextEditingController _notesCtrl;
  final List<_RentLineItem> _items = [];
  bool _saving = false;

  static const _itemTypes = [
    ('jcb_hour', 'JCB घंटे (Hours)'),
    ('jcb_minute', 'JCB मिनट (Minutes)'),
    ('breaker_hour', 'Breaker घंटे'),
    ('breaker_minute', 'Breaker मिनट'),
    ('per_trip', 'फेरा (Trip)'),
    ('per_hour', 'अन्य घंटा (Per Hour)'),
  ];

  double get _grandTotal => _items.fold(0, (s, it) => s + it.amount);

  @override
  void initState() {
    super.initState();
    final r = widget.rent;
    _vehicleId = r?.vehicleId;
    _partyId = r?.partyId;
    _driverId = r?.driverId;
    _dateCtrl = TextEditingController(text: r?.date ?? DateFormat('yyyy-MM-dd').format(DateTime.now()));
    _locCtrl = TextEditingController(text: r?.location ?? '');
    _notesCtrl = TextEditingController(text: r?.notes ?? '');
    if (r != null && r.items.isNotEmpty) {
      for (final it in r.items) {
        _items.add(_RentLineItem(
          itemType: it['itemType']?.toString() ?? 'jcb_hour',
          qty: (it['quantity'] ?? 1).toString(),
          rate: (it['rate'] ?? 0).toString(),
        ));
      }
    } else {
      _items.add(_RentLineItem(
        itemType: r?.billingMode ?? 'jcb_hour',
        qty: (r?.quantity ?? 1).toString(),
        rate: (r?.rate ?? 1100).toString(),
      ));
    }
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _locCtrl.dispose();
    _notesCtrl.dispose();
    for (final it in _items) {
      it.dispose();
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
      final serializedItems = _items
          .map((it) => {
                'itemType': it.itemType,
                'quantity': double.tryParse(it.qtyCtrl.text) ?? 1,
                'rate': double.tryParse(it.rateCtrl.text) ?? 0,
              })
          .toList();

      final body = {
        'date': _dateCtrl.text.trim(),
        'vehicleId': _vehicleId,
        'partyId': _partyId,
        'driverId': _driverId,
        'billingMode': _items.length > 1 ? 'multi_item' : _items.first.itemType,
        'items': serializedItems,
        'quantity': double.tryParse(_items.first.qtyCtrl.text) ?? 1,
        'rate': double.tryParse(_items.first.rateCtrl.text) ?? 0,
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
                if (veh != null && widget.rent == null && _items.isNotEmpty) {
                  _items.first.rateCtrl.text = veh.defaultHourlyRate.toString();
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
            TextFormField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'तारीख (YYYY-MM-DD)')),
            const SizedBox(height: 16),

            // Multi-item Billing Section (JCB Hours, Minutes, Breaker Hours/Min, Trip)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('काम का विवरण (Multi-Item Billing)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                TextButton.icon(
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text('आइटम जोड़ें'),
                  onPressed: () {
                    setState(() => _items.add(_RentLineItem(itemType: 'breaker_hour', qty: '1', rate: '1500')));
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            ..._items.asMap().entries.map((entry) {
              final idx = entry.key;
              final it = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _itemTypes.any((e) => e.$1 == it.itemType) ? it.itemType : 'jcb_hour',
                            decoration: const InputDecoration(labelText: 'प्रकार (Item)'),
                            items: _itemTypes
                                .map((t) => DropdownMenuItem(value: t.$1, child: Text(t.$2)))
                                .toList(),
                            onChanged: (v) => setState(() => it.itemType = v ?? 'jcb_hour'),
                          ),
                        ),
                        if (_items.length > 1)
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                            onPressed: () {
                              setState(() {
                                it.dispose();
                                _items.removeAt(idx);
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: it.qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'मात्रा (Qty)'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: it.rateCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'रेट (₹)'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text('₹${it.amount.toStringAsFixed(0)}',
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success)),
                      ],
                    ),
                  ],
                ),
              );
            }),

            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.successLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('कुल बिल राशि:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  Text(
                    '₹${_grandTotal.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.success),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _locCtrl, decoration: const InputDecoration(labelText: 'साइट / लोकेशन')),
            const SizedBox(height: 12),
            TextFormField(controller: _notesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'नोट्स / विवरण')),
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
