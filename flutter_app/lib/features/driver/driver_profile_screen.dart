import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/language_switcher.dart';

class DriverProfileScreen extends StatefulWidget {
  const DriverProfileScreen({super.key});

  @override
  State<DriverProfileScreen> createState() => _DriverProfileScreenState();
}

class _DriverProfileScreenState extends State<DriverProfileScreen> {
  Map<String, dynamic>? _salary;

  @override
  void initState() {
    super.initState();
    _loadSalary();
  }

  Future<void> _loadSalary() async {
    final driverId = context.read<AuthProvider>().user?.driverId;
    if (driverId == null || driverId.isEmpty) return;
    try {
      final res = await ApiClient.get('/drivers/$driverId/advances');
      if (mounted) {
        setState(() => _salary = res['salary'] as Map<String, dynamic>?);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final data = context.watch<AppDataProvider>();
    final user = auth.user;
    final s = auth.strings;
    final vehicle = data.vehicles.isNotEmpty ? data.vehicles.first : null;

    return RefreshIndicator(
      onRefresh: _loadSalary,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: AppColors.darkNavy,
                  child: const Icon(Icons.person, color: Colors.white, size: 32),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user?.name ?? 'Driver',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      Text(user?.mobile ?? '', style: const TextStyle(color: AppColors.textSecondary)),
                      if (vehicle != null)
                        Text('वाहन: ${vehicle.name}',
                            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_salary != null) ...[
            const SizedBox(height: 14),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('इस महीने की हाज़िरी व सैलरी',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const Divider(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _MiniStat('Full', '${_salary!['fullDays'] ?? 0}', AppColors.success),
                      _MiniStat('Half', '${_salary!['halfDays'] ?? 0}', AppColors.warning),
                      _MiniStat('Absent', '${_salary!['absentDays'] ?? 0}', AppColors.danger),
                    ],
                  ),
                  const Divider(height: 18),
                  Text('कुल कमाई: ₹${_salary!['grossEarned'] ?? 0}'),
                  Text('उपाड़ लिया: ₹${_salary!['totalAdvance'] ?? 0}',
                      style: const TextStyle(color: AppColors.danger)),
                  const SizedBox(height: 4),
                  Text(
                    'बाकी सैलरी: ₹${_salary!['netPayable'] ?? 0}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          const AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('भाषा चुनें (Language)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                SizedBox(height: 10),
                LanguageSwitcher(),
              ],
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 54)),
            icon: const Icon(Icons.sync),
            label: Text(s.syncNow),
            onPressed: () async {
              final ok = await OfflineSyncService.syncNow();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok ? 'सभी रिकॉर्ड सिंक हो गए!' : 'इंटरनेट उपलब्ध नहीं है'),
                    backgroundColor: ok ? AppColors.success : AppColors.warning,
                  ),
                );
              }
            },
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              minimumSize: const Size(double.infinity, 56),
            ),
            icon: const Icon(Icons.logout),
            label: Text(s.logout),
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: s.logout,
                message: 'क्या आप वाकई लॉग आउट करना चाहते हैं?',
                confirmText: s.logout,
              );
              if (ok && context.mounted) {
                await auth.logout();
              }
            },
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String val;
  final Color color;
  const _MiniStat(this.label, this.val, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(val, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}
