import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/biometric_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/language_switcher.dart';
import '../../models/user_model.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final u = context.read<AuthProvider>().user;
    _nameCtrl.text = u?.name ?? '';
    _mobileCtrl.text = u?.mobile ?? '';
    _emailCtrl.text = u?.email ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _emailCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _updateOwnProfile() async {
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        if (_mobileCtrl.text.trim().isNotEmpty) 'mobile': _mobileCtrl.text.trim(),
        if (_emailCtrl.text.trim().isNotEmpty) 'email': _emailCtrl.text.trim(),
        if (_newPassCtrl.text.trim().isNotEmpty) 'newPassword': _newPassCtrl.text.trim(),
      };
      final res = await ApiClient.patch('/auth/me', body: body);
      final updated = UserModel.fromJson(Map<String, dynamic>.from(res['user'] as Map));
      await context.read<AuthProvider>().setUser(updated);
      _newPassCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('प्रोफाइल व पासवर्ड अपडेट हो गया!'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    final s = auth.strings;

    return Scaffold(
      appBar: AppBar(title: Text(s.profile)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: AppColors.darkNavy,
                  child: Text(
                    (user?.name.isNotEmpty == true ? user!.name[0] : 'U').toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user?.name ?? '-', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text(user?.mobile ?? user?.email ?? '', style: const TextStyle(color: AppColors.textSecondary)),
                      Text('Role: ${(user?.role ?? '').toUpperCase()}',
                          style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600, fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (user?.isAdmin == true) ...[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('मेरा नंबर, ईमेल व पासवर्ड बदलें',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 12),
                  TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'नाम')),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _mobileCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'मोबाइल नंबर'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'ईमेल'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _newPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'नया पासवर्ड (खाली छोड़ें तो नहीं बदलेगा)'),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: _saving ? null : _updateOwnProfile,
                    child: Text(_saving ? 'अपडेट हो रहा है...' : 'प्रोफाइल अपडेट करें'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.fingerprint, color: AppColors.primary, size: 22),
                    SizedBox(width: 8),
                    Text('फिंगरप्रिंट लॉगिन सेटअप / टेस्ट',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'फोन का फिंगरप्रिंट सेंसर जांचें। अगर एडमिन ने अनुमति दी है, तो लॉगिन स्क्रीन पर सीधे फिंगरप्रिंट से लॉगिन होगा।',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('फिंगरप्रिंट टेस्ट करें'),
                  onPressed: () async {
                    final available = await BiometricService.isSupported();
                    if (!available) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('इस फोन में फिंगरप्रिंट सेट नहीं है। फोन की Settings > Security में जाकर फिंगरप्रिंट जोड़ें।'),
                            backgroundColor: AppColors.warning,
                          ),
                        );
                      }
                      return;
                    }
                    final ok = await BiometricService.authenticate(reason: 'फिंगरप्रिंट वेरीफाई करें');
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ok
                              ? 'फिंगरप्रिंट सही काम कर रहा है!'
                              : 'फिंगरप्रिंट रद्द या अमान्य रहा।'),
                          backgroundColor: ok ? AppColors.success : AppColors.danger,
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('भाषा चुनें (Language)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                SizedBox(height: 10),
                LanguageSwitcher(),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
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
                context.read<AppDataProvider>().clearAll();
                await auth.logout();
              }
            },
          ),
        ],
      ),
    );
  }
}
