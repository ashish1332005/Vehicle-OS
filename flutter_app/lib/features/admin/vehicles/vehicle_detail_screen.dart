import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../models/vehicle_model.dart';
import '../service/service_form_screen.dart';
import 'vehicle_form_screen.dart';

class VehicleDetailScreen extends StatelessWidget {
  final VehicleModel vehicle;
  const VehicleDetailScreen({super.key, required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final workHistory = data.rentEntries.where((r) => r.vehicleId == vehicle.id).toList();
    final expenseHistory = data.expenses.where((e) => e.vehicleId == vehicle.id).toList();

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(vehicle.name),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => VehicleFormScreen(vehicle: vehicle)),
              ),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'जानकारी'),
              Tab(text: 'काम इतिहास'),
              Tab(text: 'खर्च'),
              Tab(text: 'सर्विस व डॉक्यूमेंट'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(vehicle.registrationNo,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.darkNavy)),
                      const SizedBox(height: 8),
                      Text('प्रकार: ${vehicle.type.toUpperCase()} • ट्रैकिंग: ${vehicle.trackingMode}'),
                      Text('वर्तमान घंटे: ${vehicle.currentHours} hrs'),
                      Text('वर्तमान KM: ${vehicle.currentKm} km'),
                      Text('डिफ़ॉल्ट रेट: ₹${vehicle.defaultHourlyRate}/hr | ₹${vehicle.defaultTripRate}/trip'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('सर्विस स्टेटस', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('इंजन ऑयल (हर ${vehicle.engineOilIntervalHours.toInt()} hrs)'),
                          vehicle.engineOilStatus.isDue
                              ? StatusBadge.danger('DUE')
                              : StatusBadge.success('${vehicle.engineOilStatus.hoursRemaining.toInt()} hrs बाकी'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('ट्रांसमिशन (हर ${vehicle.transmissionIntervalHours.toInt()} hrs)'),
                          vehicle.transmissionStatus.isDue
                              ? StatusBadge.danger('DUE')
                              : StatusBadge.success('${vehicle.transmissionStatus.hoursRemaining.toInt()} hrs बाकी'),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: workHistory.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = workHistory[i];
                return AppCard(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.partyName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${r.date} • ${r.quantity} ${r.billingMode.replaceAll('_', ' ')}'),
                        ],
                      ),
                      Text('₹${r.totalAmount.toStringAsFixed(0)}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success)),
                    ],
                  ),
                );
              },
            ),
            ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: expenseHistory.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final e = expenseHistory[i];
                return AppCard(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.categoryNameHi ?? e.categoryKey, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${e.date} • ${e.paymentMode.toUpperCase()}'),
                        ],
                      ),
                      Text('₹${e.amount.toStringAsFixed(0)}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.danger)),
                    ],
                  ),
                );
              },
            ),
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('वाहन दस्तावेज़', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 10),
                      Text('Insurance Expiry: ${vehicle.insuranceExpiry ?? "-"}'),
                      Text('Fitness Expiry: ${vehicle.fitnessExpiry ?? "-"}'),
                      Text('Permit Expiry: ${vehicle.permitExpiry ?? "-"}'),
                      Text('PUC Expiry: ${vehicle.pucExpiry ?? "-"}'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  icon: const Icon(Icons.build),
                  label: const Text('नई सर्विस रिकॉर्ड करें'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ServiceFormScreen(vehicle: vehicle)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
