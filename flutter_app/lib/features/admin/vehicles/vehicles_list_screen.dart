import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/status_badge.dart';
import 'vehicle_detail_screen.dart';
import 'vehicle_form_screen.dart';

class VehiclesListScreen extends StatefulWidget {
  const VehiclesListScreen({super.key});

  @override
  State<VehiclesListScreen> createState() => _VehiclesListScreenState();
}

class _VehiclesListScreenState extends State<VehiclesListScreen> {
  String _search = '';
  String _typeFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final filtered = data.vehicles.where((v) {
      final matchesType = _typeFilter == 'all' || v.type == _typeFilter;
      final q = _search.toLowerCase();
      final matchesQ = q.isEmpty ||
          v.name.toLowerCase().contains(q) ||
          v.registrationNo.toLowerCase().contains(q);
      return matchesType && matchesQ;
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'वाहन नाम या नंबर खोजें...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(minimumSize: const Size(140, 52)),
                  icon: const Icon(Icons.add),
                  label: const Text('वाहन जोड़ें'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const VehicleFormScreen()),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: ['all', 'jcb', 'tractor', 'dumper', 'trolley', 'other'].map((t) {
                final selected = _typeFilter == t;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(t.toUpperCase()),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(color: selected ? Colors.white : AppColors.text),
                    onSelected: (_) => setState(() => _typeFilter = t),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: filtered.isEmpty
                ? EmptyState(
                    icon: Icons.agriculture_outlined,
                    message: 'कोई वाहन नहीं मिला',
                    actionLabel: 'वाहन जोड़ें',
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const VehicleFormScreen()),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => data.loadVehicles(),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) {
                        final v = filtered[i];
                        final isRunning = data.runningTimers.any((t) => t.vehicleId == v.id);
                        return AppCard(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => VehicleDetailScreen(vehicle: v)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: AppColors.primaryLight,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.agriculture, color: AppColors.primary),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(v.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                    Text('${v.registrationNo} • ${v.type.toUpperCase()}',
                                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                                    const SizedBox(height: 4),
                                    Text(
                                      'रीडिंग: ${v.currentHours} hrs${v.currentKm > 0 ? ' • ${v.currentKm} km' : ''} | रेट: ₹${v.defaultHourlyRate}/hr',
                                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (isRunning)
                                    StatusBadge.success('RUNNING')
                                  else
                                    StatusBadge.info('AVAILABLE'),
                                  if (v.hasServiceAlert) ...[
                                    const SizedBox(height: 4),
                                    StatusBadge.warning('SERVICE DUE'),
                                  ],
                                  if (v.docAlerts.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    StatusBadge.danger('DOC EXPIRY'),
                                  ],
                                ],
                              ),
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
