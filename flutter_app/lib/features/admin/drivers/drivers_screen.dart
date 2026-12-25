import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/status_badge.dart';
import 'attendance_screen.dart';
import 'driver_detail_screen.dart';
import 'driver_form_screen.dart';
import 'salary_screen.dart';

class DriversScreen extends StatefulWidget {
  const DriversScreen({super.key});

  @override
  State<DriversScreen> createState() => _DriversScreenState();
}

class _DriversScreenState extends State<DriversScreen> {
  List<dynamic> _allDrivers = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAllDrivers();
  }

  Future<void> _loadAllDrivers() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/drivers', query: {'activeOnly': 'false'});
      _allDrivers = res['data'] as List<dynamic>? ?? [];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _toggleActive(Map<String, dynamic> d, bool value) async {
    try {
      await ApiClient.put('/drivers/${d['id']}', body: {'isActive': value});
      await _loadAllDrivers();
      await context.read<AppDataProvider>().loadDrivers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(value ? '${d['name']} Active हो गया!' : '${d['name']} Deactive हो गया!'),
            backgroundColor: value ? AppColors.success : AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(minimumSize: const Size(140, 48)),
                  icon: const Icon(Icons.person_add),
                  label: const Text('ड्राइवर जोड़ें'),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => const DriverFormScreen()));
                    await _loadAllDrivers();
                  },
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
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadAllDrivers,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      itemCount: _allDrivers.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) {
                        final d = Map<String, dynamic>.from(_allDrivers[i] as Map);
                        final isActive = d['isActive'] == true || d['isActive'] == 1;
                        final name = d['name']?.toString() ?? '-';
                        return AppCard(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DriverDetailScreen(
                                driverId: d['id'].toString(),
                                driverName: name,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: isActive ? AppColors.darkNavy : AppColors.textMuted,
                                backgroundImage: (d['photoUrl']?.toString().isNotEmpty == true)
                                    ? NetworkImage(
                                        d['photoUrl'].toString().startsWith('http')
                                            ? d['photoUrl'].toString()
                                            : '${ApiConfig.baseUrl}${d['photoUrl']}',
                                      )
                                    : null,
                                child: (d['photoUrl']?.toString().isNotEmpty == true)
                                    ? null
                                    : Text(
                                        name.isNotEmpty ? name[0].toUpperCase() : 'D',
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                                      ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                    Text('${d['mobile'] ?? "-"} • ${d['assignedVehicleName'] ?? "No vehicle"}',
                                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                                    Text(
                                      d['salaryType'] == 'daily_rate'
                                          ? 'दिहाड़ी: ₹${d['salaryAmount']}/दिन'
                                          : 'मासिक सैलरी: ₹${d['salaryAmount']}/महीना',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Column(
                                    children: [
                                      isActive ? StatusBadge.success('ACTIVE') : StatusBadge.danger('OFF'),
                                      Switch(
                                        value: isActive,
                                        activeColor: AppColors.success,
                                        onChanged: (val) => _toggleActive(d, val),
                                      ),
                                    ],
                                  ),
                                  IconButton(
                                    tooltip: 'Edit Driver',
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.only(right: 2),
                                    icon: const Icon(Icons.edit_outlined, color: AppColors.darkNavy, size: 20),
                                    onPressed: () async {
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute(builder: (_) => DriverFormScreen(driver: d)),
                                      );
                                      await _loadAllDrivers();
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Delete (Backup)',
                                    icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 20),
                                    onPressed: () => deleteWithBackup(
                                      context,
                                      apiPath: '/drivers/${d['id']}',
                                      entityType: 'driver',
                                      originalId: d['id'].toString(),
                                      label: name,
                                      onSuccess: () async {
                                        await _loadAllDrivers();
                                        if (mounted) await context.read<AppDataProvider>().loadDrivers();
                                      },
                                    ),
                                  ),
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
