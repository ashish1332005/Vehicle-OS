import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/providers/app_data_provider.dart';
import 'core/providers/auth_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/loading_view.dart';
import 'features/admin/admin_shell.dart';
import 'features/auth/login_screen.dart';
import 'features/driver/driver_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()..init()),
        ChangeNotifierProvider(create: (_) => AppDataProvider()),
      ],
      child: const VehicleMachineryApp(),
    ),
  );
}

class VehicleMachineryApp extends StatelessWidget {
  const VehicleMachineryApp({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return MaterialApp(
      title: auth.strings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildTheme(language: auth.language),
      home: _resolveHome(auth),
    );
  }

  Widget _resolveHome(AuthProvider auth) {
    if (!auth.initialized) {
      return const Scaffold(body: LoadingView(message: 'लोड हो रहा है...'));
    }
    if (!auth.isAuthenticated) {
      return const LoginScreen();
    }
    // Strictly separate Driver UI from Admin UI based on role
    if (auth.user!.isDriver) {
      return const DriverShell();
    }
    return const AdminShell();
  }
}
