import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/language_switcher.dart';

class DriverProfileScreen extends StatelessWidget {
  const DriverProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final data = context.watch<AppDataProvider>();
    final user = auth.user;
    final s = auth.strings;
    final vehicle = data.vehicles.isNotEmpty ? data.vehicles.first : null;

    return ListView(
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
    );
  }
}
