import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../models/credit_part_model.dart';

class CreditPartsScreen extends StatelessWidget {
  const CreditPartsScreen({super.key});

  Future<void> _reconcileBill(BuildContext context, CreditPartModel cp) async {
    final amountCtrl = TextEditingController();
    final billCtrl = TextEditingController();
    String mode = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('बिल राशि दर्ज करें — ${cp.shopName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('सामान: ${cp.itemDescription}', style: const TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'पक्का बिल अमाउंट (₹) *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: billCtrl,
                decoration: const InputDecoration(labelText: 'बिल नंबर (वैकल्पिक)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: mode,
                decoration: const InputDecoration(labelText: 'पेमेंट मोड'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                ],
                onChanged: (v) => setD(() => mode = v ?? 'cash'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(120, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('खर्च में जोड़ें'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && (double.tryParse(amountCtrl.text) ?? 0) > 0) {
      await ApiClient.post('/credit-parts/${cp.id}/reconcile', body: {
        'amount': double.parse(amountCtrl.text),
        'billNo': billCtrl.text.trim().isEmpty ? null : billCtrl.text.trim(),
        'billedDate': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'paymentMode': mode,
      });
      final data = context.read<AppDataProvider>();
      await Future.wait([data.loadCreditParts(), data.loadExpenses(), data.loadAlerts()]);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('बिल कन्फर्म हुआ और खर्च (Expenses) में जुड़ गया!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    }
  }

  Future<void> _addCreditPart(BuildContext context) async {
    final shopCtrl = TextEditingController();
    final itemCtrl = TextEditingController();
    final vehicles = context.read<AppDataProvider>().vehicles;
    String? vehicleId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('नया उधार पार्ट्स जोड़ें'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String?>(
                value: vehicleId,
                decoration: const InputDecoration(labelText: 'वाहन'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('-- सामान्य --')),
                  ...vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))),
                ],
                onChanged: (v) => setD(() => vehicleId = v),
              ),
              const SizedBox(height: 10),
              TextField(controller: shopCtrl, decoration: const InputDecoration(labelText: 'दुकान का नाम *')),
              const SizedBox(height: 10),
              TextField(controller: itemCtrl, decoration: const InputDecoration(labelText: 'सामान विवरण *')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('सेव'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && shopCtrl.text.trim().isNotEmpty && itemCtrl.text.trim().isNotEmpty) {
      await ApiClient.post('/credit-parts', body: {
        'vehicleId': vehicleId,
        'shopName': shopCtrl.text.trim(),
        'itemDescription': itemCtrl.text.trim(),
      });
      await context.read<AppDataProvider>().loadCreditParts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('उधार पार्ट्स'),
        onPressed: () => _addCreditPart(context),
      ),
      body: data.creditParts.isEmpty
          ? const EmptyState(
              icon: Icons.inventory_2_outlined,
              message: 'कोई उधार स्पेयर पार्ट्स एंट्री नहीं है',
            )
          : RefreshIndicator(
              onRefresh: () => data.loadCreditParts(),
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: data.creditParts.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (ctx, i) {
                  final cp = data.creditParts[i];
                  return AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(cp.shopName,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            ),
                            cp.isPending
                                ? StatusBadge.warning('बिल बाकी')
                                : StatusBadge.success('₹${cp.billedAmount?.toStringAsFixed(0)}'),
                            IconButton(
                              tooltip: 'Delete (Backup)',
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.only(left: 6),
                              icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                              onPressed: () => deleteWithBackup(
                                context,
                                apiPath: '/credit-parts/${cp.id}',
                                entityType: 'credit_part',
                                originalId: cp.id,
                                label: '${cp.shopName} — ${cp.itemDescription}',
                                onSuccess: () => data.loadCreditParts(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('सामान: ${cp.itemDescription}'),
                        Text('${cp.date} • वाहन: ${cp.vehicleName ?? "-"} • ड्राइवर: ${cp.driverName ?? "-"}',
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        if (cp.isPending) ...[
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('बिल राशि दर्ज करें व खर्च में जोड़ें'),
                            onPressed: () => _reconcileBill(context, cp),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
