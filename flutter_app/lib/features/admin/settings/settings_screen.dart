import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/language_switcher.dart';
import '../trash/trash_backup_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _bizCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  final _expiryDaysCtrl = TextEditingController();
  List<dynamic> _users = [];
  List<dynamic> _auditLogs = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _bizCtrl.dispose();
    _upiCtrl.dispose();
    _expiryDaysCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await ApiClient.get('/settings');
      final map = res['data'] as Map<String, dynamic>? ?? {};
      _bizCtrl.text = map['business_name']?.toString() ?? '';
      _upiCtrl.text = map['upi_id']?.toString() ?? '';
      _expiryDaysCtrl.text = map['doc_expiry_alert_days']?.toString() ?? '15';
      final usersRes = await ApiClient.get('/auth/users');
      _users = usersRes['data'] as List<dynamic>? ?? [];
      final auditRes = await ApiClient.get('/audit-logs', query: {'limit': '15'});
      _auditLogs = auditRes['data'] as List<dynamic>? ?? [];
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _saveSettings() async {
    setState(() => _saving = true);
    try {
      await ApiClient.put('/settings', body: {
        'business_name': _bizCtrl.text.trim(),
        'upi_id': _upiCtrl.text.trim(),
        'doc_expiry_alert_days': _expiryDaysCtrl.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('सेटिंग्स सेव हो गईं!'), backgroundColor: AppColors.success),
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

  Future<void> _createUserAccount() async {
    final nameCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController(text: '1234');
    String role = 'driver';
    bool fpEnabled = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('नया ड्राइवर / स्टाफ लॉगिन बनाएं'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'नाम *')),
                const SizedBox(height: 10),
                TextField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'मोबाइल नंबर *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'ईमेल (optional)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  decoration: const InputDecoration(labelText: 'पासवर्ड / PIN *'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(labelText: 'रोल (Role)'),
                  items: const [
                    DropdownMenuItem(value: 'driver', child: Text('Driver (ड्राइवर)')),
                    DropdownMenuItem(value: 'operator', child: Text('Operator (ऑपरेटर)')),
                    DropdownMenuItem(value: 'manager', child: Text('Manager (मैनेजर)')),
                  ],
                  onChanged: (v) => setD(() => role = v ?? 'driver'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('फिंगरप्रिंट लॉगिन अनुमति', style: TextStyle(fontSize: 13)),
                  value: fpEnabled,
                  onChanged: (v) => setD(() => fpEnabled = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('बनाएं'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      if (nameCtrl.text.trim().isEmpty || mobileCtrl.text.trim().length < 10) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('कृपया नाम और 10 अंकों का मोबाइल नंबर ज़रूर भरें!'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }
      try {
        await ApiClient.post('/auth/users', body: {
          'name': nameCtrl.text.trim(),
          'mobile': mobileCtrl.text.trim(),
          if (emailCtrl.text.trim().isNotEmpty) 'email': emailCtrl.text.trim(),
          'password': passCtrl.text.trim().isEmpty ? '1234' : passCtrl.text.trim(),
          'role': role,
          'language': 'hi',
          'fingerprintEnabled': fpEnabled,
        });
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('नया लॉगिन अकाउंट बन गया!'), backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  Future<void> _editUserCredentials(Map<String, dynamic> u) async {
    final mobileCtrl = TextEditingController(text: u['mobile']?.toString() ?? '');
    final emailCtrl = TextEditingController(text: u['email']?.toString() ?? '');
    final passCtrl = TextEditingController();
    bool fpEnabled = u['fingerprintEnabled'] != false;
    bool isActive = u['isActive'] != false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text('${u['name']} — लॉगिन अपडेट करें'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              TextField(
                controller: mobileCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'मोबाइल नंबर'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'ईमेल'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'नया पासवर्ड (optional)'),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('अकाउंट चालू (Active / Deactive)', style: TextStyle(fontSize: 14)),
                value: isActive,
                activeColor: AppColors.success,
                onChanged: (v) => setD(() => isActive = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('फिंगरप्रिंट लॉगिन अनुमति', style: TextStyle(fontSize: 14)),
                value: fpEnabled,
                onChanged: (v) => setD(() => fpEnabled = v),
              ),
            ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('अपडेट'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        final body = <String, dynamic>{
          if (mobileCtrl.text.trim().isNotEmpty) 'mobile': mobileCtrl.text.trim(),
          if (emailCtrl.text.trim().isNotEmpty) 'email': emailCtrl.text.trim(),
          if (passCtrl.text.trim().isNotEmpty) 'password': passCtrl.text.trim(),
          'fingerprintEnabled': fpEnabled,
          'isActive': isActive,
        };
        await ApiClient.patch('/auth/users/${u['id']}', body: body);
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('यूज़र अकाउंट अपडेट हो गया!'), backgroundColor: AppColors.success),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AuthProvider>().strings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('भाषा सेटिंग्स (Language)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 10),
              LanguageSwitcher(),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          color: AppColors.primaryLight,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('डिलीट बैकअप (Trash)')),
              body: const TrashBackupScreen(),
            )),
          ),
          child: const Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.primary,
                child: Icon(Icons.restore_from_trash, color: AppColors.darkNavy),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('डिलीट बैकअप / ट्रैश (Restore)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text('हटाया गया कोई भी डेटा वापस लाएं या हमेशा के लिए हटाएं',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppColors.darkNavy),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('बिज़नेस एवं अलर्ट सेटिंग्स', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(controller: _bizCtrl, decoration: const InputDecoration(labelText: 'बिज़नेस का नाम')),
              const SizedBox(height: 10),
              TextField(controller: _upiCtrl, decoration: const InputDecoration(labelText: 'UPI ID (WhatsApp रिमाइंडर हेतु)')),
              const SizedBox(height: 10),
              TextField(
                controller: _expiryDaysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'डॉक्यूमेंट एक्सपायरी अलर्ट (दिन पहले)'),
              ),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: _saving ? null : _saveSettings,
                child: Text(_saving ? 'सेव हो रहा है...' : s.save),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text('स्टाफ / ड्राइवर अकाउंट प्रबंधन',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
              icon: const Icon(Icons.person_add, size: 16),
              label: const Text('नया लॉगिन', style: TextStyle(fontSize: 13)),
              onPressed: _createUserAccount,
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._users.map((raw) {
          final u = Map<String, dynamic>.from(raw as Map);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${u['name']} (${u['role'].toString().toUpperCase()})',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                          '${u['mobile'] ?? '-'} • ${u['isActive'] == false ? 'DEACTIVE' : 'ACTIVE'} • FP: ${u['fingerprintEnabled'] == false ? 'OFF' : 'ON'}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit Mobile/Email/Password',
                    icon: const Icon(Icons.edit_outlined, color: AppColors.primary),
                    onPressed: () => _editUserCredentials(u),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 18),
        const Text('ऑडिट लॉग (Audit Logs — किसने कौन-सी एंट्री की)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        ..._auditLogs.map((raw) {
          final log = Map<String, dynamic>.from(raw as Map);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${log['userName']} (${log['action']})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(log['summary']?.toString() ?? '', style: const TextStyle(fontSize: 13)),
                  Text(
                    () {
                      final raw = log['createdAt']?.toString() ?? '';
                      final dt = DateTime.tryParse(raw);
                      if (dt == null) return raw;
                      final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
                      return DateFormat('dd-MM-yyyy hh:mm a').format(ist);
                    }(),
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
