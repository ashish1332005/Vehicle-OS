import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/language_switcher.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/user_profile_screen.dart';
import 'notifications/notifications_screen.dart';
import 'credit_parts/credit_parts_screen.dart';
import 'dashboard/admin_dashboard_screen.dart';
import 'drivers/drivers_screen.dart';
import 'expenses/expenses_screen.dart';
import 'parties/parties_screen.dart';
import 'rent/rent_list_screen.dart';
import 'reports/reports_screen.dart';
import 'service/service_screen.dart';
import 'settings/settings_screen.dart';
import 'timer/live_timer_screen.dart';
import 'map/fleet_map_screen.dart';
import 'calendar/calendar_attachments_screen.dart';
import 'ledger/day_ledger_screen.dart';
import 'vehicles/vehicles_list_screen.dart';

class AdminNavItem {
  final String label;
  final IconData icon;
  const AdminNavItem(this.label, this.icon);
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppDataProvider>().loadAll();
    });
  }

  void _navigate(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final data = context.watch<AppDataProvider>();
    final s = auth.strings;
    final isDesktop = ResponsiveLayout.isDesktop(context);

    final navItems = [
      AdminNavItem(s.dashboard, Icons.dashboard_outlined),
      AdminNavItem('रोज़ खाता (Day Ledger)', Icons.menu_book_outlined),
      AdminNavItem(s.vehicles, Icons.agriculture_outlined),
      AdminNavItem(s.rent, Icons.receipt_long_outlined),
      AdminNavItem(s.liveTimer, Icons.timer_outlined),
      AdminNavItem('लाइव मैप', Icons.map_outlined),
      AdminNavItem('कैलेंडर फाइलें', Icons.calendar_month_outlined),
      AdminNavItem(s.expenses, Icons.account_balance_wallet_outlined),
      AdminNavItem(s.drivers, Icons.badge_outlined),
      AdminNavItem(s.parties, Icons.people_outline),
      AdminNavItem(s.service, Icons.build_outlined),
      AdminNavItem(s.creditParts, Icons.inventory_2_outlined),
      AdminNavItem(s.reports, Icons.bar_chart_outlined),
      AdminNavItem(s.settings, Icons.settings_outlined),
    ];

    final screens = [
      AdminDashboardScreen(onNavigate: _navigate),
      const DayLedgerScreen(),
      const VehiclesListScreen(),
      const RentListScreen(),
      const LiveTimerScreen(),
      const FleetMapScreen(),
      const CalendarAttachmentsScreen(),
      const ExpensesScreen(),
      const DriversScreen(),
      const PartiesScreen(),
      const ServiceScreen(),
      const CreditPartsScreen(),
      const ReportsScreen(),
      const SettingsScreen(),
    ];

    final sidebar = Container(
      width: 256,
      color: AppColors.darkNavy,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.warning,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.construction, color: AppColors.darkNavy, size: 22),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'FleetManager',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
              itemCount: navItems.length,
              itemBuilder: (ctx, i) {
                final active = i == _selectedIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: active ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        _navigate(i);
                        if (!isDesktop) Navigator.pop(ctx);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        child: Row(
                          children: [
                            Icon(
                              navItems[i].icon,
                              color: active ? Colors.white : Colors.white70,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                navItems[i].label,
                                style: TextStyle(
                                  color: active ? Colors.white : Colors.white70,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (i == 11 && data.pendingCreditParts.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.warning,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${data.pendingCreditParts.length}',
                                  style: const TextStyle(
                                    color: AppColors.darkNavy,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.white70),
            title: Text(s.logout, style: const TextStyle(color: Colors.white70)),
            onTap: () => auth.logout(),
          ),
        ],
      ),
    );

    final topBar = AppBar(
      title: Text(
        navItems[_selectedIndex].label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
      ),
      actions: [
        IconButton(
          tooltip: 'Notifications',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          ),
          icon: const Icon(Icons.notifications_outlined),
        ),
        IconButton(
          tooltip: s.refresh,
          onPressed: () => data.loadAll(),
          icon: const Icon(Icons.refresh),
        ),
        const LanguageSwitcher(compact: true),
        IconButton(
          tooltip: s.profile,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const UserProfileScreen()),
          ),
          icon: const Icon(Icons.account_circle_outlined),
        ),
        const SizedBox(width: 8),
      ],
    );

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            sidebar,
            Expanded(
              child: Column(
                children: [
                  topBar,
                  const Divider(height: 1),
                  Expanded(child: screens[_selectedIndex]),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: topBar,
      drawer: Drawer(child: sidebar),
      body: screens[_selectedIndex],
    );
  }
}
