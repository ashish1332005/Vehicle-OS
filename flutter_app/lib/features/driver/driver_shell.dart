import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/language_switcher.dart';
import 'driver_home_screen.dart';
import 'driver_profile_screen.dart';
import 'driver_spare_parts_screen.dart';
import 'driver_work_history_screen.dart';

/// Driver bottom navigation with EXACTLY 4 simple items:
/// 1. Home  2. My Work  3. Spare Parts  4. Profile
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

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.darkNavy,
        foregroundColor: Colors.white,
        title: Text(titles[_index], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
        actions: const [
          LanguageSwitcher(compact: true),
          SizedBox(width: 4),
        ],
      ),
      body: SafeArea(child: screens[_index]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        height: 74,
        backgroundColor: AppColors.card,
        indicatorColor: AppColors.primaryLight,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined, size: 28),
            selectedIcon: const Icon(Icons.home, color: AppColors.primary, size: 28),
            label: s.driverHome,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined, size: 28),
            selectedIcon: const Icon(Icons.history, color: AppColors.primary, size: 28),
            label: s.myWork,
          ),
          NavigationDestination(
            icon: const Icon(Icons.build_outlined, size: 28),
            selectedIcon: const Icon(Icons.build, color: AppColors.primary, size: 28),
            label: s.spareParts,
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline, size: 28),
            selectedIcon: const Icon(Icons.person, color: AppColors.primary, size: 28),
            label: s.profile,
          ),
        ],
      ),
    );
  }
}
