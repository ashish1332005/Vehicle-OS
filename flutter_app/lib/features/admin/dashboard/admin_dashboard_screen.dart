import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/status_badge.dart';
import '../drivers/driver_form_screen.dart';
import '../expenses/expense_form_screen.dart';
import '../parties/party_form_screen.dart';
import '../rent/rent_form_screen.dart';
import '../vehicles/vehicle_form_screen.dart';

/// Compact, low-scroll KhataBook-style Admin Dashboard.
/// Entire business health is visible in one glance above the fold.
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
    final serviceDueCount = data.alerts.where((a) => a.type.startsWith('service_')).length;
    final isDesktop = ResponsiveLayout.isDesktop(context);

    return RefreshIndicator(
      onRefresh: () => data.loadAll(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          // Hero Today's Earning Card (JCB Yellow high-visibility banner)
          AppCard(
            color: AppColors.primary,
            borderColor: AppColors.primaryDark,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: () => onNavigate(3),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.todayIncome.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.darkNavy,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '₹${_fmt(c['rentEarnedToday'])}',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: AppColors.darkNavy,
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('चालू: $runningCount / $totalVehicles',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                    const SizedBox(height: 4),
                    Text('सर्विस अलर्ट: $serviceDueCount',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.darkNavy)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Compact 2x2 Bento KPI Grid (minimal scrolling!)
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: isDesktop ? 2.2 : 1.75,
            children: [
              _CompactKpi(
                label: s.monthIncome,
                value: '₹${_fmt(c['rentThisMonth'])}',
                color: AppColors.success,
                icon: Icons.trending_up,
                onTap: () => onNavigate(3),
              ),
              _CompactKpi(
                label: s.totalExpenses,
                value: '₹${_fmt(c['monthExpenses'])}',
                color: AppColors.danger,
                icon: Icons.account_balance_wallet_outlined,
                onTap: () => onNavigate(7),
              ),
              _CompactKpi(
                label: s.pendingPayments,
                value: '₹${_fmt(c['pendingFromParties'])}',
                color: AppColors.danger,
                icon: Icons.pending_actions,
                onTap: () => onNavigate(9),
              ),
              _CompactKpi(
                label: s.salaryPending,
                value: '₹${_fmt(c['driverSalaryPending'])}',
                color: AppColors.darkNavy,
                icon: Icons.payments_outlined,
                onTap: () => onNavigate(8),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Compact Supplier / Petrol Pump Payable Banner (1-tap to Bahi-Khata!)
          AppCard(
            color: AppColors.card,
            borderColor: ((c['totalPayableToSuppliers'] as num?)?.toDouble() ?? 0) > 0
                ? AppColors.danger
                : AppColors.border,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => onNavigate(11),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.storefront_outlined, color: AppColors.darkNavy, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'दुकानों / पंप को देना (Payable)',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '₹${_fmt(c['totalPayableToSuppliers'])}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: ((c['totalPayableToSuppliers'] as num?)?.toDouble() ?? 0) > 0
                              ? AppColors.danger
                              : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
                if (((c['pendingCreditParts'] as num?)?.toInt() ?? 0) > 0) ...[
                  StatusBadge.warning('${c['pendingCreditParts']} बाकी बिल'),
                  const SizedBox(width: 6),
                ],
                const Icon(Icons.chevron_right, color: AppColors.darkNavy),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Single-row Horizontal Quick Actions Strip (zero extra height!)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _QuickChip('+ किराया', Icons.add_circle_outline, AppColors.success,
                    () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RentFormScreen()))),
                _QuickChip('+ खर्च', Icons.remove_circle_outline, AppColors.danger,
                    () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseFormScreen()))),
                _QuickChip('+ वाहन', Icons.agriculture, AppColors.darkNavy,
                    () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VehicleFormScreen()))),
                _QuickChip('+ पार्टी', Icons.person_add_outlined, AppColors.primaryDark,
                    () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PartyFormScreen()))),
                _QuickChip('+ ड्राइवर', Icons.badge_outlined, AppColors.darkNavy,
                    () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DriverFormScreen()))),
                _QuickChip('+ Category', Icons.category_outlined, AppColors.primaryDark,
                    () => _showAddCategoryDialog(context)),
                _QuickChip('पंप / दुकान खाता', Icons.menu_book_outlined, AppColors.primaryDark, () => onNavigate(11)),
                _QuickChip('कैश / ऑनलाइन', Icons.account_balance_outlined, AppColors.success, () => onNavigate(15)),
                _QuickChip('लाइव मैप', Icons.map_outlined, AppColors.success, () => onNavigate(5)),
                _QuickChip('कैलेंडर', Icons.calendar_month, AppColors.darkNavy, () => onNavigate(6)),
                _QuickChip('बैकअप / ट्रैश', Icons.restore_from_trash_outlined, AppColors.danger, () => onNavigate(13)),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Running Machines (only shown when active, saving scroll!)
          if (data.runningTimers.isNotEmpty) ...[
            SectionHeader(
              title: 'चल रही मशीनें (${data.runningTimers.length})',
              trailing: TextButton(
                onPressed: () => onNavigate(5),
                child: const Text('मैप देखें →'),
              ),
            ),
            const SizedBox(height: 6),
            ...data.runningTimers.take(2).map(
                  (t) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      onTap: () => onNavigate(4),
                      child: Row(
                        children: [
                          const Icon(Icons.play_circle_filled, color: AppColors.success, size: 28),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.vehicleName, style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text('${t.driverName} • ${t.partyName ?? "-"}',
                                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                              ],
                            ),
                          ),
                          t.isPaused
                              ? StatusBadge.warning('ब्रेक')
                              : StatusBadge.success('चालू'),
                        ],
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 10),
          ],

          // Top 3 Urgent Alerts
          if (data.alerts.isNotEmpty) ...[
            SectionHeader(
              title: 'मुख्य अलर्ट (${data.alerts.length})',
              trailing: TextButton(
                onPressed: () => onNavigate(10),
                child: const Text('सभी →'),
              ),
            ),
            const SizedBox(height: 6),
            ...data.alerts.take(3).map(
                  (a) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AppCard(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Icon(
                            a.severity == 'critical' ? Icons.error_outline : Icons.warning_amber_rounded,
                            color: a.severity == 'critical' ? AppColors.danger : AppColors.warning,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${a.title}: ${a.message}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 10),
          ],

          // Top 3 Recent Rent Entries
          SectionHeader(
            title: 'हाल का किराया',
            trailing: TextButton(
              onPressed: () => onNavigate(3),
              child: const Text('सभी देखें →'),
            ),
          ),
          const SizedBox(height: 6),
          if (data.rentEntries.isEmpty)
            const AppCard(child: Text('अभी कोई किराया एंट्री नहीं है।'))
          else
            ...data.rentEntries.take(3).map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AppCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.partyName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                Text('${r.date} • ${r.vehicleName}',
                                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                              ],
                            ),
                          ),
                          Text(
                            '₹${_fmt(r.totalAmount)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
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

  String _fmt(dynamic v) => NumberFormat.decimalPattern('en_IN').format(((v as num?)?.toDouble() ?? 0).round());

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
            TextField(controller: enCtrl, decoration: const InputDecoration(labelText: 'Category Name (English) *')),
            const SizedBox(height: 10),
            TextField(controller: hiCtrl, decoration: const InputDecoration(labelText: 'हिंदी नाम (Optional)')),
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

class _CompactKpi extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  const _CompactKpi({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickChip(this.label, this.icon, this.color, this.onTap);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        avatar: Icon(icon, color: color, size: 18),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        backgroundColor: AppColors.card,
        side: const BorderSide(color: AppColors.border),
        onPressed: onTap,
      ),
    );
  }
}
