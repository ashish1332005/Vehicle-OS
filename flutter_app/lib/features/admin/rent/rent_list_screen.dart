import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../models/rent_model.dart';
import 'rent_detail_screen.dart';
import 'rent_form_screen.dart';

class RentListScreen extends StatelessWidget {
  const RentListScreen({super.key});

  Map<String, List<RentModel>> _clusterByDate(List<RentModel> entries) {
    final map = <String, List<RentModel>>{};
    for (final r in entries) {
      map.putIfAbsent(r.date, () => []).add(r);
    }
    final sortedKeys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return {for (final k in sortedKeys) k: map[k]!};
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final total = data.rentEntries.fold<double>(0, (s, e) => s + e.totalAmount);
    final clusters = _clusterByDate(data.rentEntries);

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: AppCard(
                    color: AppColors.primaryLight,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'कुल किराया (${clusters.length} date clusters)',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                        Text(
                          '₹${total.toStringAsFixed(0)} (${data.rentEntries.length} एंट्री)',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.darkNavy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(minimumSize: const Size(140, 56)),
                  icon: const Icon(Icons.add),
                  label: const Text('नया किराया'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const RentFormScreen()),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: data.rentEntries.isEmpty
                ? EmptyState(
                    icon: Icons.receipt_long_outlined,
                    message: 'अभी कोई किराया एंट्री नहीं है',
                    actionLabel: 'किराया जोड़ें',
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const RentFormScreen()),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => data.loadRent(),
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      children: clusters.entries.map((entry) {
                        final dateStr = entry.key;
                        final items = entry.value;
                        final dayTotal = items.fold<double>(0, (s, r) => s + r.totalAmount);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: AppCard(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              children: [
                                // Date Cluster Header
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: AppColors.background,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.calendar_today, size: 15, color: AppColors.darkNavy),
                                          const SizedBox(width: 8),
                                          Text(
                                            dateStr,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                              color: AppColors.darkNavy,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '(${items.length})',
                                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        '₹${dayTotal.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                          color: AppColors.darkNavy,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                // Clustered entries
                                ...items.map(
                                  (r) => InkWell(
                                    onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => RentDetailScreen(rent: r)),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  r.partyName,
                                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                                ),
                                                Text(
                                                  '${r.vehicleName} • ${r.quantity} ${r.billingMode.replaceAll('_', ' ')} × ₹${r.rate}',
                                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                                ),
                                                if (r.location != null && r.location!.isNotEmpty)
                                                  Text(r.location!, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            '₹${r.totalAmount.toStringAsFixed(0)}',
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.success,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Edit',
                                            constraints: const BoxConstraints(),
                                            padding: const EdgeInsets.only(left: 6),
                                            icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.darkNavy),
                                            onPressed: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => RentFormScreen(rent: r)),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Delete (Backup)',
                                            constraints: const BoxConstraints(),
                                            padding: const EdgeInsets.only(left: 6),
                                            icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                                            onPressed: () => deleteWithBackup(
                                              context,
                                              apiPath: '/rent/${r.id}',
                                              entityType: 'rent',
                                              originalId: r.id,
                                              label: '${r.partyName} — ₹${r.totalAmount.toStringAsFixed(0)}',
                                              onSuccess: () => data.loadAll(),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
