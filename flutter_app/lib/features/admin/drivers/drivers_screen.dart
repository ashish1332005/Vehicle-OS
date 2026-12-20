import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/status_badge.dart';
import 'attendance_screen.dart';
import 'driver_form_screen.dart';
import 'salary_screen.dart';

class DriversScreen extends StatelessWidget {
  const DriversScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(minimumSize: const Size(150, 48)),
                  icon: const Icon(Icons.person_add),
                  label: const Text('ड्राइवर जोड़ें'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DriverFormScreen()),
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.checklist),
                  label: const Text('बल्क हाज़िरी'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AttendanceScreen()),
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('सैलरी व उपाड़'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SalaryScreen()),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => data.loadDrivers(),
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: data.drivers.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final d = data.drivers[i];
                  return AppCard(
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: AppColors.darkNavy,
                          child: Text(
                            d.name.isNotEmpty ? d.name[0].toUpperCase() : 'D',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(d.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                              Text('${d.mobile ?? "-"} • ${d.assignedVehicleName ?? "No vehicle"}',
                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                              Text(
                                d.salaryType == 'daily_rate'
                                    ? 'दिहाड़ी: ₹${d.salaryAmount.toStringAsFixed(0)}/दिन'
                                    : 'मासिक सैलरी: ₹${d.salaryAmount.toStringAsFixed(0)}/महीना',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        if (d.licenseAlert != null)
                          StatusBadge.warning('LICENSE EXP')
                        else
                          StatusBadge.success('ACTIVE'),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
