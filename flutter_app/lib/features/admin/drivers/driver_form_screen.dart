import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';

class DriverFormScreen extends StatefulWidget {
  final Map<String, dynamic>? driver;
  const DriverFormScreen({super.key, this.driver});

  @override
  State<DriverFormScreen> createState() => _DriverFormScreenState();
}

class _DriverFormScreenState extends State<DriverFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _fatherCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _salaryCtrl = TextEditingController();
  final _licCtrl = TextEditingController();
  final _licExpCtrl = TextEditingController();
  final _loginPassCtrl = TextEditingController(text: '1234');
  final _picker = ImagePicker();
  Uint8List? _photoBytes;
  String? _photoName;
  String? _existingPhotoUrl;
  String _salaryType = 'fixed_monthly';
  String? _vehicleId;
  final Set<String> _allowedVehicleIds = {};
  bool _createLogin = true;
  bool _fingerprintEnabled = true;
  bool _saving = false;

  bool get _isEdit => widget.driver != null;

  @override
  void initState() {
    super.initState();
    final d = widget.driver;
    if (d != null) {
      _nameCtrl.text = d['name']?.toString() ?? '';
      _fatherCtrl.text = d['fatherName']?.toString() ?? '';
      _mobileCtrl.text = d['mobile']?.toString() ?? '';
      _salaryCtrl.text = d['salaryAmount']?.toString() ?? '';
      _licCtrl.text = d['licenseNo']?.toString() ?? '';
      _licExpCtrl.text = d['licenseExpiry']?.toString() ?? '';
      _salaryType = d['salaryType']?.toString() ?? 'fixed_monthly';
      _vehicleId = d['assignedVehicleId']?.toString();
      final allowed = d['allowedVehicleIds'];
      if (allowed is List) {
        for (final x in allowed) {
          if (x != null && x.toString().isNotEmpty) _allowedVehicleIds.add(x.toString());
        }
      }
      _existingPhotoUrl = d['photoUrl']?.toString();
      _createLogin = false;
    }
  }

  @override
  void dispose() {
    for (final c in [_nameCtrl, _fatherCtrl, _mobileCtrl, _salaryCtrl, _licCtrl, _licExpCtrl, _loginPassCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource src) async {
    try {
      final p = await _picker.pickImage(source: src, imageQuality: 70, maxWidth: 800);
      if (p != null) {
        final bytes = await p.readAsBytes();
        if (mounted) {
          setState(() {
            _photoBytes = bytes;
            _photoName = p.name.isNotEmpty ? p.name : 'driver.jpg';
          });
        }
      }
    } catch (_) {}
  }

  String _fullPhotoUrl(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    return '${ApiConfig.baseUrl}$raw';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isEdit && _createLogin && _mobileCtrl.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ऐप लॉगिन बनाने के लिए 10 अंकों का मोबाइल नंबर जरूरी है'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      String? photoUrl = _existingPhotoUrl;
      if (_photoBytes != null) {
        try {
          final up = await ApiClient.uploadBytes(
            bytes: _photoBytes!,
            filename: _photoName ?? 'driver.jpg',
            entityType: 'driver',
            entityId: widget.driver?['id']?.toString() ?? 'new',
            category: 'driver_photo',
          );
          photoUrl = (up['data'] as Map?)?['url']?.toString() ?? photoUrl;
        } catch (_) {}
      }

      final body = {
        'name': _nameCtrl.text.trim(),
        'fatherName': _fatherCtrl.text.trim().isEmpty ? null : _fatherCtrl.text.trim(),
        if (photoUrl != null && photoUrl.isNotEmpty) 'photoUrl': photoUrl,
        'mobile': _mobileCtrl.text.trim().isEmpty ? null : _mobileCtrl.text.trim(),
        'salaryType': _salaryType,
        'salaryAmount': double.tryParse(_salaryCtrl.text) ?? 0,
        'licenseNo': _licCtrl.text.trim().isEmpty ? null : _licCtrl.text.trim(),
        'licenseExpiry': _licExpCtrl.text.trim().isEmpty ? null : _licExpCtrl.text.trim(),
        'assignedVehicleId': _vehicleId,
        'allowedVehicleIds': _allowedVehicleIds.toList(),
      };

      String msg;
      if (_isEdit) {
        await ApiClient.put('/drivers/${widget.driver!['id']}', body: body);
        msg = 'ड्राइवर अपडेट हो गया!';
      } else {
        final res = await ApiClient.post('/drivers', body: body);
        final createdDriverId = (res['data'] as Map?)?['id']?.toString();
        msg = 'ड्राइवर जुड़ गया!';

        if (_createLogin && createdDriverId != null && _mobileCtrl.text.trim().isNotEmpty) {
          try {
            await ApiClient.post('/auth/users', body: {
              'name': _nameCtrl.text.trim(),
              'mobile': _mobileCtrl.text.trim(),
              'password': _loginPassCtrl.text.trim().isEmpty ? '1234' : _loginPassCtrl.text.trim(),
              'role': 'driver',
              'language': 'hi',
              'driverId': createdDriverId,
              'fingerprintEnabled': _fingerprintEnabled,
            });
            msg = 'ड्राइवर व लॉगिन अकाउंट दोनों बन गए!';
          } catch (e) {
            msg = 'ड्राइवर बन गया (लॉगिन त्रुटि: $e)';
          }
        }
      }

      await context.read<AppDataProvider>().loadDrivers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppColors.success),
        );
        Navigator.pop(context, true);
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
    final vehicles = context.watch<AppDataProvider>().vehicles;
    final hasExisting = _existingPhotoUrl != null && _existingPhotoUrl!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'ड्राइवर संपादित करें' : 'नया ड्राइवर जोड़ें')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Driver Photo Picker
            Center(
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 44,
                    backgroundColor: AppColors.primaryLight,
                    backgroundImage: _photoBytes != null
                        ? MemoryImage(_photoBytes!)
                        : (hasExisting ? NetworkImage(_fullPhotoUrl(_existingPhotoUrl)) as ImageProvider : null),
                    child: (_photoBytes == null && !hasExisting)
                        ? const Icon(Icons.person, size: 46, color: AppColors.darkNavy)
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: const Text('कैमरा'),
                        onPressed: () => _pickPhoto(ImageSource.camera),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('गैलरी'),
                        onPressed: () => _pickPhoto(ImageSource.gallery),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'ड्राइवर का नाम *'),
              validator: (v) => v == null || v.trim().isEmpty ? 'नाम जरूरी है' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _fatherCtrl,
              decoration: const InputDecoration(labelText: 'पिता का नाम (optional)'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mobileCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'मोबाइल नंबर (लॉगिन ID) *'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _salaryType,
              decoration: const InputDecoration(labelText: 'वेतन प्रकार (Salary Type)'),
              items: const [
                DropdownMenuItem(value: 'fixed_monthly', child: Text('मासिक सैलरी (Monthly)')),
                DropdownMenuItem(value: 'daily_rate', child: Text('दैनिक दिहाड़ी (Daily Wage)')),
              ],
              onChanged: (v) => setState(() => _salaryType = v ?? 'fixed_monthly'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _salaryCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'सैलरी / दिहाड़ी राशि (₹) *'),
              validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? 'राशि दर्ज करें' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: vehicles.any((v) => v.id == _vehicleId) ? _vehicleId : null,
              decoration: const InputDecoration(labelText: 'मुख्य असाइन वाहन (Default Vehicle)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('-- कोई नहीं --')),
                ...vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))),
              ],
              onChanged: (v) => setState(() => _vehicleId = v),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primaryDark),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '🚜 ड्राइवर को अलॉट गाड़ियाँ (सिर्फ़ चुनी हुई गाड़ियाँ दिखेंगी)',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppColors.darkNavy),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _allowedVehicleIds.isEmpty
                        ? 'कोई लॉक नहीं — अभी इस ड्राइवर को सभी गाड़ियाँ दिखेंगी। चुनने के लिए नीचे टैप करें:'
                        : 'चुनी गई गाड़ियाँ (${_allowedVehicleIds.length}) — ड्राइवर सिर्फ़ इन्हीं में से बदल सकता है:',
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: vehicles.map((v) {
                      final sel = _allowedVehicleIds.contains(v.id);
                      return FilterChip(
                        label: Text(
                          v.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: sel ? AppColors.primary : AppColors.darkNavy,
                          ),
                        ),
                        selected: sel,
                        selectedColor: AppColors.darkNavy,
                        checkmarkColor: AppColors.primary,
                        backgroundColor: Colors.white,
                        onSelected: (on) {
                          setState(() {
                            if (on) {
                              _allowedVehicleIds.add(v.id);
                              _vehicleId ??= v.id;
                            } else {
                              _allowedVehicleIds.remove(v.id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _licCtrl, decoration: const InputDecoration(labelText: 'लाइसेंस नंबर')),
            const SizedBox(height: 12),
            TextFormField(
              controller: _licExpCtrl,
              decoration: const InputDecoration(labelText: 'लाइसेंस एक्सपायरी (YYYY-MM-DD)'),
            ),
            if (!_isEdit) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('ड्राइवर का ऐप लॉगिन भी बनाएं',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      value: _createLogin,
                      onChanged: (v) => setState(() => _createLogin = v),
                    ),
                    if (_createLogin) ...[
                      TextFormField(
                        controller: _loginPassCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ड्राइवर पासवर्ड / PIN (उदा. 1234)',
                          fillColor: Colors.white,
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('फिंगरप्रिंट लॉगिन अनुमति दें', style: TextStyle(fontSize: 13)),
                        value: _fingerprintEnabled,
                        onChanged: (v) => setState(() => _fingerprintEnabled = v),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'सेव हो रहा है...' : (_isEdit ? 'ड्राइवर अपडेट करें' : 'ड्राइवर सेव करें')),
            ),
          ],
        ),
      ),
    );
  }
}
