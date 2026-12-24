import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/biometric_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/language_switcher.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _idCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _remember = true;
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    _checkBiometric();
  }

  Future<void> _checkBiometric() async {
    final supported = await BiometricService.isSupported();
    final saved = await BiometricService.hasSavedBiometric();
    if (mounted) setState(() => _bioAvailable = supported && saved);
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final id = _idCtrl.text.trim();
    final pass = _passCtrl.text;
    final ok = await auth.login(id, pass);
    if (ok) {
      if (_remember && (auth.user?.fingerprintEnabled ?? true)) {
        await BiometricService.saveCredentialsForBiometric(id, pass);
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(auth.error ?? 'Login failed'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _fingerprintLogin() async {
    final auth = context.read<AuthProvider>();
    final creds = await BiometricService.getSavedCredentials();
    if (creds == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('पहले एक बार मोबाइल और पासवर्ड से लॉगिन करें')),
        );
      }
      return;
    }
    final verified = await BiometricService.authenticate();
    if (!verified) return;
    final ok = await auth.login(creds['identifier']!, creds['password']!);
    if (ok && auth.user?.fingerprintEnabled == false) {
      await auth.logout();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('एडमिन ने आपका फिंगरप्रिंट एक्सेस बंद कर रखा है।'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } else if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(auth.error ?? 'Fingerprint login failed'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final s = auth.strings;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppColors.darkNavy,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.construction,
                            color: AppColors.warning,
                            size: 34,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        s.appTitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.darkNavy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'JCB • Tractor • Dumper • Trolley',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      ),
                      const SizedBox(height: 18),
                      const Center(child: LanguageSwitcher()),
                      const SizedBox(height: 22),

                      TextFormField(
                        controller: _idCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: s.mobileOrEmail,
                          prefixIcon: const Icon(Icons.phone_android),
                        ),
                        validator: (v) =>
                            v == null || v.trim().length < 3 ? 'Valid mobile or email required' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passCtrl,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                          labelText: s.password,
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (v) =>
                            v == null || v.isEmpty ? 'Password required' : null,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Checkbox(
                            value: _remember,
                            activeColor: AppColors.primary,
                            onChanged: (v) => setState(() => _remember = v ?? true),
                          ),
                          Expanded(child: Text(s.rememberLogin, style: const TextStyle(fontSize: 14))),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        onPressed: auth.loading ? null : _submit,
                        child: auth.loading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                              )
                            : Text(s.login),
                      ),
                      if (_bioAvailable) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 56),
                            side: const BorderSide(color: AppColors.success, width: 1.5),
                          ),
                          icon: const Icon(Icons.fingerprint, color: AppColors.success, size: 30),
                          label: const Text(
                            'फिंगरप्रिंट से लॉगिन करें',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.success),
                          ),
                          onPressed: auth.loading ? null : _fingerprintLogin,
                        ),
                      ],
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.admin_panel_settings_outlined, size: 18, color: AppColors.darkNavy),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'नया अकाउंट या पासवर्ड बदलने के लिए एडमिन / मालिक से संपर्क करें।',
                                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
