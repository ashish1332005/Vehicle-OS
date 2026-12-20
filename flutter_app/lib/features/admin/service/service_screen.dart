import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/status_badge.dart';
import 'service_form_screen.dart';

class ServiceScreen extends StatelessWidget {
  const ServiceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([data.loadVehicles(), data.loadAlerts()]);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('मशीन सर्विस स्टेटस', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(minimumSize: const Size(140, 46)),
                icon: const Icon(Icons.build),
                label: const Text('सर्विस जोड़ें'),
                onPressed: data.vehicles.isEmpty
                    ? null
                    : () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ServiceFormScreen(vehicle: data.vehicles.first)),
                        ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...data.vehicles.map(
            (v) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text('${v.name} (${v.registrationNo})',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                        Text('${v.currentHours} hrs',
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('इंजन ऑयल (हर ${v.engineOilIntervalHours.toInt()} hrs)'),
                        v.engineOilStatus.isDue
                            ? StatusBadge.danger('DUE NOW')
                            : v.engineOilStatus.isUpcoming
                                ? StatusBadge.warning('${v.engineOilStatus.hoursRemaining.toInt()} hrs बाकी')
                                : StatusBadge.success('${v.engineOilStatus.hoursRemaining.toInt()} hrs बाकी'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('ट्रांसमिशन (हर ${v.transmissionIntervalHours.toInt()} hrs)'),
                        v.transmissionStatus.isDue
                            ? StatusBadge.danger('DUE NOW')
                            : StatusBadge.success('${v.transmissionStatus.hoursRemaining.toInt()} hrs बाकी'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.build_circle_outlined, size: 18),
                        label: const Text('सर्विस दर्ज करें'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ServiceFormScreen(vehicle: v)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
