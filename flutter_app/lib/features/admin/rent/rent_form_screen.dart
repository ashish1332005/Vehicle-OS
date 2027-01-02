import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/voice_search_field.dart';
import '../../../models/rent_model.dart';

class _RentLineItem {
  String itemType;
  final TextEditingController hoursCtrl;
  final TextEditingController minsCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController rateCtrl;

  _RentLineItem({
    required this.itemType,
    String hours = '1',
    String mins = '0',
    String qty = '1',
    String rate = '1500',
  })  : hoursCtrl = TextEditingController(text: hours),
        minsCtrl = TextEditingController(text: mins),
        qtyCtrl = TextEditingController(text: qty),
        rateCtrl = TextEditingController(text: rate);

  bool get isTimeHourMode =>
      itemType == 'jcb_hour' || itemType == 'breaker_hour' || itemType == 'per_hour';

  int get totalMinutes {
    final h = int.tryParse(hoursCtrl.text.trim()) ?? 0;
    final m = int.tryParse(minsCtrl.text.trim()) ?? 0;
    return (h * 60) + m;
  }

  double get amount {
    final r = double.tryParse(rateCtrl.text.trim()) ?? 0;
    if (isTimeHourMode) {
      return ((totalMinutes * r) / 60).roundToDouble();
    }
    final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
    return (q * r).roundToDouble();
  }

  String get calculationBreakdown {
    final r = double.tryParse(rateCtrl.text.trim()) ?? 0;
    if (isTimeHourMode) {
      final mins = totalMinutes;
      final perMin = r / 60;
      return '$mins मिनट × ₹${perMin.toStringAsFixed(2)}/मिनट = ₹${amount.toStringAsFixed(0)}';
    }
    return '${qtyCtrl.text} × ₹${r.toStringAsFixed(0)} = ₹${amount.toStringAsFixed(0)}';
  }

  Map<String, dynamic> toApiMap() {
    final r = double.tryParse(rateCtrl.text.trim()) ?? 0;
    if (isTimeHourMode) {
      final mins = totalMinutes;
      return {
        'itemType': itemType == 'breaker_hour' ? 'breaker_minute' : 'jcb_minute',
        'label': '${mins ~/ 60} घं ${mins % 60} मि',
        'quantity': mins > 0 ? mins : 1,
        'rate': r / 60,
      };
    }
    return {
      'itemType': itemType,
      'label': itemType.replaceAll('_', ' '),
      'quantity': double.tryParse(qtyCtrl.text.trim()) ?? 1,
      'rate': r,
    };
  }

  void dispose() {
    hoursCtrl.dispose();
    minsCtrl.dispose();
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }
}

class RentFormScreen extends StatefulWidget {
  final RentModel? rent;
  final String? preselectedPartyId;
  const RentFormScreen({super.key, this.rent, this.preselectedPartyId});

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
  late final TextEditingController _discountCtrl;
  final List<_RentLineItem> _items = [];
  bool _saving = false;

  static const _itemTypes = [
    ('jcb_hour', 'JCB (घंटे + मिनट)'),
    ('breaker_hour', 'Breaker (घंटे + मिनट)'),
    ('jcb_minute', 'JCB मिनट (Direct)'),
    ('breaker_minute', 'Breaker मिनट (Direct)'),
    ('per_trip', 'फेरा (Trip)'),
  ];

  double get _grandTotal => _items.fold(0, (s, it) => s + it.amount);
  double get _discount => (double.tryParse(_discountCtrl.text.trim()) ?? 0).clamp(0, _grandTotal);
  double get _finalTotal => (_grandTotal - _discount).clamp(0, double.infinity);

  @override
  void initState() {
    super.initState();
    final r = widget.rent;
    _vehicleId = r?.vehicleId;
    _partyId = r?.partyId ?? widget.preselectedPartyId;
    _driverId = r?.driverId;
    _dateCtrl = TextEditingController(text: r?.date ?? DateFormat('yyyy-MM-dd').format(DateTime.now()));
    _locCtrl = TextEditingController(text: r?.location ?? '');
    _notesCtrl = TextEditingController(text: r?.notes ?? '');
    _discountCtrl = TextEditingController(text: r != null ? r.discountAmount.round().toString() : '0');

    if (r != null && r.items.isNotEmpty) {
      for (final it in r.items) {
        final type = it['itemType']?.toString() ?? 'jcb_hour';
        final qty = (it['quantity'] as num?)?.toDouble() ?? 1;
        final rate = (it['rate'] as num?)?.toDouble() ?? 0;
        if (type == 'jcb_minute' || type == 'breaker_minute') {
          final mins = qty.round();
          _items.add(_RentLineItem(
            itemType: type == 'breaker_minute' ? 'breaker_hour' : 'jcb_hour',
            hours: (mins ~/ 60).toString(),
            mins: (mins % 60).toString(),
            rate: (rate * 60).round().toString(),
          ));
        } else {
          _items.add(_RentLineItem(
            itemType: type,
            qty: qty.toString(),
            rate: rate.toString(),
          ));
        }
      }
    } else if (r != null) {
      final isHr = r.billingMode == 'per_hour' || r.billingMode == 'jcb_hour' || r.billingMode == 'breaker_hour';
      if (isHr) {
        final totalMins = (r.quantity * 60).round();
        _items.add(_RentLineItem(
          itemType: r.billingMode == 'breaker_hour' ? 'breaker_hour' : 'jcb_hour',
          hours: (totalMins ~/ 60).toString(),
          mins: (totalMins % 60).toString(),
          rate: r.rate.round().toString(),
        ));
      } else {
        _items.add(_RentLineItem(
          itemType: r.billingMode,
          qty: r.quantity.toString(),
          rate: r.rate.toString(),
        ));
      }
    } else {
      _items.add(_RentLineItem(itemType: 'jcb_hour', hours: '1', mins: '0', rate: '1500'));
    }
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _locCtrl.dispose();
    _notesCtrl.dispose();
    _discountCtrl.dispose();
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
    for (final it in _items) {
      if (it.isTimeHourMode && it.totalMinutes <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('कृपया कम से कम 1 मिनट या 1 घंटा दर्ज करें'), backgroundColor: AppColors.danger),
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      final serializedItems = _items.map((it) => it.toApiMap()).toList();
      final body = {
        'date': _dateCtrl.text.trim(),
        'vehicleId': _vehicleId,
        'partyId': _partyId,
        'driverId': _driverId,
        'billingMode': _items.length > 1 ? 'multi_item' : _items.first.itemType,
        'items': serializedItems,
        'quantity': _items.first.isTimeHourMode
            ? _items.first.totalMinutes
            : (double.tryParse(_items.first.qtyCtrl.text) ?? 1),
        'rate': double.tryParse(_items.first.rateCtrl.text) ?? 0,
        'discountAmount': _discount.round(),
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
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            DropdownButtonFormField<String>(
              value: data.vehicles.any((v) => v.id == _vehicleId) ? _vehicleId : null,
              decoration: const InputDecoration(labelText: 'वाहन चुनें (Vehicle) *'),
              items: data.vehicles
                  .map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.registrationNo})')))
                  .toList(),
              onChanged: (v) {
                setState(() => _vehicleId = v);
                final matches = data.vehicles.where((e) => e.id == v);
                final veh = matches.isEmpty ? null : matches.first;
                if (veh != null && widget.rent == null && _items.isNotEmpty) {
                  _items.first.rateCtrl.text = veh.defaultHourlyRate.round().toString();
                  setState(() {});
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: data.parties.any((p) => p.id == _partyId) ? _partyId : null,
              decoration: const InputDecoration(labelText: 'पार्टी / ग्राहक चुनें *'),
              items: data.parties
                  .map((p) => DropdownMenuItem(value: p.id, child: Text(p.displayLabel, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) => setState(() => _partyId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: (_driverId != null && data.drivers.any((d) => d.id == _driverId)) ? _driverId : null,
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

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('काम व सही समय हिसाब', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                TextButton.icon(
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text('आइटम जोड़ें'),
                  onPressed: () {
                    final vMatches = data.vehicles.where((e) => e.id == _vehicleId);
                    final veh = vMatches.isEmpty ? null : vMatches.first;
                    final brkRate = (veh != null && veh.defaultBreakerRate > 0)
                        ? veh.defaultBreakerRate.round().toString()
                        : (veh != null && veh.defaultHourlyRate > 0 ? veh.defaultHourlyRate.round().toString() : '1500');
                    setState(() => _items.add(_RentLineItem(itemType: 'breaker_hour', hours: '1', mins: '0', rate: brkRate)));
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            ..._items.asMap().entries.map((entry) {
              final idx = entry.key;
              final it = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                            onChanged: (v) {
                              final nextType = v ?? 'jcb_hour';
                              setState(() {
                                it.itemType = nextType;
                                final vMatches = data.vehicles.where((e) => e.id == _vehicleId);
                                final veh = vMatches.isEmpty ? null : vMatches.first;
                                if (veh != null) {
                                  if (nextType == 'breaker_hour' && veh.defaultBreakerRate > 0) {
                                    it.rateCtrl.text = veh.defaultBreakerRate.round().toString();
                                  } else if (nextType == 'jcb_hour' && veh.defaultHourlyRate > 0) {
                                    it.rateCtrl.text = veh.defaultHourlyRate.round().toString();
                                  } else if (nextType == 'per_trip' && veh.defaultTripRate > 0) {
                                    it.rateCtrl.text = veh.defaultTripRate.round().toString();
                                  }
                                }
                              });
                            },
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
                    if (it.isTimeHourMode)
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: it.hoursCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'घंटे (Hours)'),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: it.minsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'मिनट (Minutes)'),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: it.rateCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'रेट / घंटा (₹)'),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ],
                      )
                    else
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
                        ],
                      ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        it.calculationBreakdown,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.darkNavy),
                      ),
                    ),
                  ],
                ),
              );
            }),

            TextFormField(
              controller: _discountCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'छूट / Discount (₹, optional)',
                prefixIcon: Icon(Icons.discount_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.successLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.success),
              ),
              child: Column(
                children: [
                  if (_discount > 0) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('मूल बिल राशि:', style: TextStyle(fontSize: 13)),
                        Text('₹${_grandTotal.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('छूट (Discount):', style: TextStyle(fontSize: 13, color: AppColors.danger)),
                        Text('- ₹${_discount.toStringAsFixed(0)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.danger)),
                      ],
                    ),
                    const Divider(height: 14),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('अंतिम बिल राशि:', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      Text(
                        '₹${_finalTotal.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.success),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _locCtrl, decoration: const InputDecoration(labelText: 'साइट / लोकेशन')),
            const SizedBox(height: 12),
            VoiceSearchField(
              controller: _notesCtrl,
              language: 'hi',
              hintText: 'बोलकर विवरण / नोट्स (Narration) लिखें...',
              onChanged: (_) {},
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
