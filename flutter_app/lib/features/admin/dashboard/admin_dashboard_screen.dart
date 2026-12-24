import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../drivers/driver_form_screen.dart';
import '../expenses/expense_form_screen.dart';
import '../parties/party_form_screen.dart';
import '../rent/rent_form_screen.dart';
import '../vehicles/vehicle_form_screen.dart';

class AdminDashboardScreen extends StatelessWidget {
  final void Function(int index) onNavigate;
  const AdminDashboardScreen({super.key, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final s = context.watch<AuthProvider>().strings;
    final c = data.dashboardCards;

    if (data.loading && c.isEmpty) {
      return const LoadingView(message: 'डैशबोर्ड लोड हो रहा है...');
    }

    final totalVehicles = (c['totalVehicles'] as num?)?.toInt() ?? data.vehicles.length;
    final runningCount = (c['activeTimers'] as num?)?.toInt() ?? data.runningTimers.length;
    final availableCount = (totalVehicles - runningCount).clamp(0, totalVehicles);
    final serviceDueCount = data.alerts.where((a) => a.type.startsWith('service_')).length;

    final cols = ResponsiveLayout.gridColumns(context, desktop: 3, tablet: 2, mobile: 1);

    return RefreshIndicator(
      onRefresh: () => data.loadAll(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Quick Actions
          SectionHeader(title: s.quickActions),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _QuickActionChip(
                label: 'किराया जोड़ें (Rent)',
                icon: Icons.add_circle_outline,
                color: AppColors.primary,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RentFormScreen())),
              ),
              _QuickActionChip(
                label: 'खर्च जोड़ें (Expense)',
                icon: Icons.account_balance_wallet_outlined,
                color: AppColors.danger,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseFormScreen())),
              ),
              _QuickActionChip(
                label: 'वाहन जोड़ें (Vehicle)',
                icon: Icons.agriculture,
                color: AppColors.darkNavy,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VehicleFormScreen())),
              ),
              _QuickActionChip(
                label: 'पार्टी जोड़ें (Party)',
                icon: Icons.person_add_outlined,
                color: AppColors.success,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PartyFormScreen())),
              ),
              _QuickActionChip(
                label: 'ड्राइवर जोड़ें (Driver)',
                icon: Icons.badge_outlined,
                color: AppColors.warning,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DriverFormScreen())),
              ),
              _QuickActionChip(
                label: '+ Category',
                icon: Icons.category_outlined,
                color: AppColors.primary,
                onTap: () => _showAddCategoryDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Highlight KPI Grid
          GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: cols == 1 ? 3.5 : 2.35,
            children: [
              StatCard(
                label: s.todayIncome,
                value: '₹${_fmt(c['rentEarnedToday'])}',
                icon: Icons.today,
                color: AppColors.success,
                subtitle: '${c['rentEarnedTodayCount'] ?? 0} एंट्री',
                onTap: () => onNavigate(3),
              ),
              StatCard(
                label: s.monthIncome,
                value: '₹${_fmt(c['rentThisMonth'])}',
                icon: Icons.trending_up,
                color: AppColors.primaryDark,
                onTap: () => onNavigate(3),
              ),
              StatCard(
                label: s.totalExpenses,
                value: '₹${_fmt(c['monthExpenses'])}',
                icon: Icons.account_balance_wallet,
                color: AppColors.danger,
                subtitle: '${c['monthExpensesCount'] ?? 0} बिल',
                onTap: () => onNavigate(7),
              ),
              StatCard(
                label: s.pendingPayments,
                value: '₹${_fmt(c['pendingFromParties'])}',
                icon: Icons.pending_actions,
                color: AppColors.warning,
                onTap: () => onNavigate(9),
              ),
              StatCard(
                label: s.salaryPending,
                value: '₹${_fmt(c['driverSalaryPending'])}',
                icon: Icons.payments_outlined,
                color: AppColors.darkNavy,
                onTap: () => onNavigate(8),
              ),
              StatCard(
                label: '${s.totalVehicles} / ${s.serviceDue}',
                value: '$totalVehicles वाहन',
                icon: Icons.agriculture,
                color: serviceDueCount > 0 ? AppColors.warning : AppColors.success,
                subtitle: 'चल रहे: $runningCount • उपलब्ध: $availableCount • सर्विस: $serviceDueCount',
                onTap: () => onNavigate(2),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Running Machine Status
          SectionHeader(
            title: 'चल रही मशीनें (Running Machines)',
            trailing: TextButton(
              onPressed: () => onNavigate(3),
              child: const Text('लाइव टाइमर देखें →'),
            ),
          ),
          const SizedBox(height: 10),
          if (data.runningTimers.isEmpty)
            const AppCard(
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, color: AppColors.success),
                  SizedBox(width: 10),
                  Text('अभी कोई मशीन टाइमर चालू नहीं है। सभी वाहन उपलब्ध हैं।'),
                ],
              ),
            )
          else
            ...data.runningTimers.map(
              (t) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => onNavigate(3),
                  child: Row(
                    children: [
                      const Icon(Icons.play_circle_fill, color: AppColors.success, size: 32),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.vehicleName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            Text('ड्राइवर: ${t.driverName} • पार्टी: ${t.partyName ?? "-"}',
                                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                          ],
                        ),
                      ),
                      StatusBadge.success('RUNNING'),
                    ],
                  ),
                ),
              ),
            ),

          const SizedBox(height: 20),

          // Upcoming Service & Payment Alerts
          SectionHeader(
            title: 'अलर्ट एवं सूचनाएँ (${data.alerts.length})',
            trailing: TextButton(
              onPressed: () => onNavigate(9),
              child: const Text('सर्विस देखें →'),
            ),
          ),
          const SizedBox(height: 10),
          if (data.alerts.isEmpty)
            const AppCard(child: Text('कोई लंबित अलर्ट नहीं है।'))
          else
            ...data.alerts.take(6).map(
              (a) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        a.severity == 'critical' ? Icons.error_outline : Icons.warning_amber_rounded,
                        color: a.severity == 'critical' ? AppColors.danger : AppColors.warning,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(a.message, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                          ],
                        ),
                      ),
                      if (a.severity == 'critical')
                        StatusBadge.danger('CRITICAL')
                      else
                        StatusBadge.warning('ALERT'),
                    ],
                  ),
                ),
              ),
            ),

          const SizedBox(height: 20),

          // Recent Transactions
          SectionHeader(
            title: 'हाल के किराया लेनदेन (Recent Rent)',
            trailing: TextButton(
              onPressed: () => onNavigate(2),
              child: const Text('सभी देखें →'),
            ),
          ),
          const SizedBox(height: 10),
          ...data.rentEntries.take(5).map(
            (r) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.successLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.receipt_long, color: AppColors.success, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.partyName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${r.date} • ${r.vehicleName} (${r.quantity} ${r.billingMode.replaceAll('_', ' ')})',
                              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        ],
                      ),
                    ),
                    Text(
                      '₹${r.totalAmount.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: AppColors.success,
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

  String _fmt(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(0);

  Future<void> _showAddCategoryDialog(BuildContext context) async {
    final enCtrl = TextEditingController();
    final hiCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('नई खर्च कैटेगरी जोड़ें'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: enCtrl,
              decoration: const InputDecoration(labelText: 'Category Name (English) *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: hiCtrl,
              decoration: const InputDecoration(labelText: 'हिंदी नाम (Optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('जोड़ें'),
          ),
        ],
      ),
    );
    if (ok == true && enCtrl.text.trim().isNotEmpty) {
      await ApiClient.post('/expenses/categories', body: {
        'nameEn': enCtrl.text.trim(),
        'nameHi': hiCtrl.text.trim().isEmpty ? enCtrl.text.trim() : hiCtrl.text.trim(),
      });
      await context.read<AppDataProvider>().loadExpenses();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('नई कैटेगरी जुड़ गई!'), backgroundColor: AppColors.success),
        );
      }
    }
  }
}

class _QuickActionChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionChip({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}
