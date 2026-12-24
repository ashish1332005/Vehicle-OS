import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/language_switcher.dart';
import 'driver_home_screen.dart';
import 'driver_profile_screen.dart';
import 'driver_spare_parts_screen.dart';
import 'driver_work_history_screen.dart';

/// Driver bottom navigation with EXACTLY 4 simple items:
/// 1. Home  2. My Work  3. Spare Parts  4. Profile
/// Wrapped in SafeArea (no Android system navbar overlap) + PopScope back handling.
class DriverShell extends StatefulWidget {
  const DriverShell({super.key});

  @override
  State<DriverShell> createState() => _DriverShellState();
}

class _DriverShellState extends State<DriverShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppDataProvider>().loadAll();
    });
  }

  Future<void> _handleBack() async {
    if (_index != 0) {
      setState(() => _index = 0);
      return;
    }
    final exit = await showConfirmDialog(
      context,
      title: 'ऐप बंद करें?',
      message: 'क्या आप ऐप से बाहर निकलना चाहते हैं?',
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
    final s = context.watch<AuthProvider>().strings;

    final screens = const [
      DriverHomeScreen(),
      DriverWorkHistoryScreen(),
      DriverSparePartsScreen(),
      DriverProfileScreen(),
    ];

    final titles = [s.driverHome, s.myWork, s.spareParts, s.profile];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.darkNavy,
          leading: _index != 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _index = 0),
                )
              : null,
          title: Text(titles[_index], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
          actions: const [
            LanguageSwitcher(compact: true),
            SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: screens[_index],
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.card,
            border: Border(top: BorderSide(color: AppColors.border, width: 1)),
          ),
          child: SafeArea(
            top: false,
            child: NavigationBar(
              selectedIndex: _index,
              height: 68,
              backgroundColor: AppColors.card,
              indicatorColor: AppColors.primaryLight,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined, size: 26),
                  selectedIcon: const Icon(Icons.home, color: AppColors.darkNavy, size: 26),
                  label: s.driverHome,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.calendar_month_outlined, size: 26),
                  selectedIcon: const Icon(Icons.calendar_month, color: AppColors.darkNavy, size: 26),
                  label: s.myWork,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.build_outlined, size: 26),
                  selectedIcon: const Icon(Icons.build, color: AppColors.darkNavy, size: 26),
                  label: s.spareParts,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.person_outline, size: 26),
                  selectedIcon: const Icon(Icons.person, color: AppColors.darkNavy, size: 26),
                  label: s.profile,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
