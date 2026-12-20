import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';

class DueRemindersScreen extends StatelessWidget {
  const DueRemindersScreen({super.key});

  Future<void> _sendReminder(BuildContext context, String partyId) async {
    final lang = context.read<AuthProvider>().language;
    final res = await ApiClient.get('/parties/$partyId/whatsapp-statement', query: {'lang': lang});
    final url = (res['data'] as Map?)?['whatsappUrl']?.toString();
    if (url != null) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dueParties = context.watch<AppDataProvider>().parties.where((p) => p.dueAmount > 0).toList()
      ..sort((a, b) => b.dueAmount.compareTo(a.dueAmount));

    return Scaffold(
      appBar: AppBar(title: const Text('WhatsApp पेमेंट रिमाइंडर')),
      body: dueParties.isEmpty
          ? const EmptyState(
              icon: Icons.check_circle_outline,
              message: 'किसी भी पार्टी पर कोई बकाया नहीं है!',
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: dueParties.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final p = dueParties[i];
                return AppCard(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            Text('${p.village ?? ""} ${p.mobile ?? ""}',
                                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                            const SizedBox(height: 4),
                            Text('बकाया: ₹${p.dueAmount.toStringAsFixed(0)}',
                                style: const TextStyle(
                                    fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.danger)),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          minimumSize: const Size(120, 44),
                        ),
                        icon: const Icon(Icons.chat, size: 18),
                        label: const Text('भेजें'),
                        onPressed: () => _sendReminder(context, p.id),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
