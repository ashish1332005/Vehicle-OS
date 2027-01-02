import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/language_switcher.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/user_profile_screen.dart';
import 'calendar/calendar_attachments_screen.dart';
import 'cashbook/cashbook_diary_screen.dart';
import 'credit_parts/credit_parts_screen.dart';
import 'dashboard/admin_dashboard_screen.dart';
import 'drivers/drivers_screen.dart';
import 'expenses/expenses_screen.dart';
import 'ledger/day_ledger_screen.dart';
import 'map/fleet_map_screen.dart';
import 'notifications/notifications_screen.dart';
import 'parties/parties_screen.dart';
import 'rent/rent_list_screen.dart';
import 'reports/reports_screen.dart';
import 'service/service_screen.dart';
import 'settings/settings_screen.dart';
import 'timer/live_timer_screen.dart';
import 'trash/trash_backup_screen.dart';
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

class _AdminShellState extends State<AdminShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  Timer? _notifPoller;

  // Mobile bottom navigation maps to the 4 most important daily modules + "More" drawer
  static const List<int> _bottomScreenIndices = [0, 1, 3, 9];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      context.read<AppDataProvider>().loadAll();
      await NotificationService.init();
      await NotificationService.pollAdminNotifications();
    });
    _notifPoller = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) NotificationService.pollAdminNotifications();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifPoller?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      NotificationService.pollAdminNotifications();
    }
  }

  void _navigate(int index) {
    setState(() => _selectedIndex = index);
  }

  int get _currentBottomIndex {
    final pos = _bottomScreenIndices.indexOf(_selectedIndex);
    return pos >= 0 ? pos : 4; // Highlight "अधिक" when viewing secondary screen
  }

  Future<void> _handleBack() async {
    if (_scaffoldKey.currentState?.isDrawerOpen == true) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }
    if (_selectedIndex != 0) {
      setState(() => _selectedIndex = 0);
      return;
    }
    final exit = await showConfirmDialog(
      context,
      title: 'ऐप बंद करें?',
      message: 'क्या आप Vehicle OS से बाहर निकलना चाहते हैं?',
      confirmText: 'हाँ, बंद करें',
      cancelText: 'नहीं',
      confirmColor: AppColors.danger,
    );
    if (exit) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final data = context.watch<AppDataProvider>();
    final s = auth.strings;
    final isDesktop = ResponsiveLayout.isDesktop(context);

    final navItems = [
      AdminNavItem(s.dashboard, Icons.dashboard_outlined),
      AdminNavItem('रोज़ खाता', Icons.menu_book_outlined),
      AdminNavItem(s.vehicles, Icons.agriculture_outlined),
      const AdminNavItem('कमाई', Icons.receipt_long_outlined),
      AdminNavItem(s.liveTimer, Icons.timer_outlined),
      AdminNavItem('लाइव मैप', Icons.map_outlined),
      AdminNavItem('कैलेंडर फाइलें', Icons.calendar_month_outlined),
      const AdminNavItem('खर्च', Icons.account_balance_wallet_outlined),
      AdminNavItem(s.drivers, Icons.badge_outlined),
      AdminNavItem(s.parties, Icons.people_outline),
      AdminNavItem(s.service, Icons.build_outlined),
      AdminNavItem(s.creditParts, Icons.inventory_2_outlined),
      AdminNavItem(s.reports, Icons.bar_chart_outlined),
      const AdminNavItem('डिलीट बैकअप', Icons.restore_from_trash_outlined),
      AdminNavItem(s.settings, Icons.settings_outlined),
      const AdminNavItem('कैश / ऑनलाइन डायरी', Icons.account_balance_outlined),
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
      const TrashBackupScreen(),
      const SettingsScreen(),
      const CashbookDiaryScreen(),
    ];

    final sidebar = Container(
      width: isDesktop ? 272 : 260,
      color: AppColors.darkNavy,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(Icons.construction, color: AppColors.darkNavy, size: 24),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Vehicle OS',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19),
                        ),
                        Text(
                          isDesktop ? 'Desktop Office Pro' : 'Admin Panel',
                          style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                children: [
                  for (final section in const [
                    ('रोज़ का काम', [0, 1, 3, 9]),
                    ('हिसाब व रिपोर्ट', [15, 7, 12, 13]),
                    ('गाड़ी, ड्राइवर व मैप', [2, 8, 5, 11, 14]),
                  ]) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                      child: Text(
                        section.$1,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    for (final i in section.$2)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Material(
                          color: i == _selectedIndex ? AppColors.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              _navigate(i);
                              if (!isDesktop && Navigator.canPop(context)) Navigator.pop(context);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              child: Row(
                                children: [
                                  Icon(
                                    navItems[i].icon,
                                    color: i == _selectedIndex ? AppColors.darkNavy : Colors.white70,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      navItems[i].label,
                                      style: TextStyle(
                                        color: i == _selectedIndex ? AppColors.darkNavy : Colors.white70,
                                        fontWeight: i == _selectedIndex ? FontWeight.w800 : FontWeight.w500,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  if (i == 11 && data.pendingCreditParts.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.danger,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${data.pendingCreditParts.length}',
                                        style: const TextStyle(
                                          color: Colors.white,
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
                      ),
                  ],
                ],
              ),
            ),
            if (kIsWeb && isDesktop)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.install_desktop, color: AppColors.primary, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ब्राउज़र के ऊपर ➕ Install दबाकर Desktop App बनाएं',
                        style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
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
      ),
    );

    final topBar = AppBar(
      title: Text(
        navItems[_selectedIndex].label,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
      ),
      leading: (!isDesktop && _selectedIndex != 0)
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _selectedIndex = 0),
            )
          : null,
      actions: [
        if (isDesktop) ...[
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.darkNavy),
            icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
            label: const Text('कैश हिसाब', style: TextStyle(fontWeight: FontWeight.w800)),
            onPressed: () => _navigate(15),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.darkNavy),
            icon: const Icon(Icons.people_outline, size: 18),
            label: const Text('पार्टी', style: TextStyle(fontWeight: FontWeight.w800)),
            onPressed: () => _navigate(9),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.darkNavy),
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: const Text('कैलेंडर', style: TextStyle(fontWeight: FontWeight.w800)),
            onPressed: () => _navigate(1),
          ),
          const SizedBox(width: 6),
        ],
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
        const SizedBox(width: 4),
      ],
    );

    if (isDesktop) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _handleBack();
        },
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: AppColors.background,
          body: Row(
            children: [
              sidebar,
              Expanded(
                child: Column(
                  children: [
                    topBar,
                    const Divider(height: 1),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1320),
                          child: screens[_selectedIndex],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        key: _scaffoldKey,
        appBar: topBar,
        drawer: Drawer(child: sidebar),
        body: SafeArea(
          top: false,
          bottom: false,
          child: screens[_selectedIndex],
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.card,
            border: Border(top: BorderSide(color: AppColors.border, width: 1)),
          ),
          child: SafeArea(
            top: false,
            child: BottomNavigationBar(
              currentIndex: _currentBottomIndex,
              type: BottomNavigationBarType.fixed,
              backgroundColor: AppColors.card,
              selectedItemColor: AppColors.darkNavy,
              unselectedItemColor: AppColors.textSecondary,
              selectedFontSize: 11,
              unselectedFontSize: 10,
              iconSize: 22,
              elevation: 0,
              onTap: (idx) {
                if (idx == 4) {
                  _scaffoldKey.currentState?.openDrawer();
                } else {
                  _navigate(_bottomScreenIndices[idx]);
                }
              },
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.dashboard_outlined),
                  activeIcon: Icon(Icons.dashboard, color: AppColors.primaryDark),
                  label: 'डैशबोर्ड',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.calendar_month_outlined),
                  activeIcon: Icon(Icons.calendar_month, color: AppColors.primaryDark),
                  label: 'कैलेंडर',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.receipt_long_outlined),
                  activeIcon: Icon(Icons.receipt_long, color: AppColors.primaryDark),
                  label: 'कमाई',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.people_outline),
                  activeIcon: Icon(Icons.people, color: AppColors.primaryDark),
                  label: 'पार्टी',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.menu),
                  activeIcon: Icon(Icons.menu_open, color: AppColors.primaryDark),
                  label: 'अधिक',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
