import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/fuel_slip_ocr_service.dart';
import '../../core/services/location_service.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/voice_search_field.dart';
import '../../models/timer_model.dart';
import '../../models/vehicle_model.dart';

/// Ultra-Simple 3-Step Guided Wizard for Drivers (1 Screen = 1 Easy Question!)
/// Step 1: Customer Photo + Name (Voice/Pick) + Mobile
/// Step 2: Work Mode (Big Cards) + Village (Voice) + Meter Photo
/// Step 3: Optional Lower Rate + GIANT GREEN START BUTTON
class StartWorkWizardScreen extends StatefulWidget {
  final VehicleModel vehicle;
  final String driverId;

  const StartWorkWizardScreen({
    super.key,
    required this.vehicle,
    required this.driverId,
  });

  @override
  State<StartWorkWizardScreen> createState() => _StartWorkWizardScreenState();
}

class _StartWorkWizardScreenState extends State<StartWorkWizardScreen> {
  int _step = 0; // 0, 1, 2
  late VehicleModel _selectedVehicle;
  String? _selectedPartyId;
  String? _selectedVillageFilter;
  bool _isWalkInCash = false;
  String _selectedMode = 'per_hour';
  String _workName = 'JCB खुदाई';
  final _custNameCtrl = TextEditingController();
  final _custMobileCtrl = TextEditingController();
  final _custVillageCtrl = TextEditingController();
  final _agreedRateCtrl = TextEditingController();
  final _startReadingCtrl = TextEditingController();
  final _picker = ImagePicker();
  File? _custPhoto;
  File? _meterPhoto;
  bool _scanningMeter = false;
  bool _busy = false;

  static const _workPresets = [
    ('per_hour', 'JCB खुदाई', Icons.agriculture),
    ('breaker_hour', 'ब्रेकर काम', Icons.hardware),
    ('per_trip', 'फेरा / ट्रिप', Icons.local_shipping),
  ];

  @override
  void initState() {
    super.initState();
    _selectedVehicle = widget.vehicle;
    // Always silently refresh vehicles & parties so newly added machines/renamed parties show up immediately!
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AppDataProvider>().loadForDriver().catchError((_) {});
      }
    });
  }

  String _shortVehicleLabel(VehicleModel v) {
    final reg = v.registrationNo.trim();
    final match = RegExp(r'(\d{4})\s*$').firstMatch(reg);
    if (match != null) return match.group(1)!;
    return v.name;
  }

  List<VehicleModel> _sortedVehicles(List<VehicleModel> list) {
    final copy = List<VehicleModel>.from(list);
    copy.sort((a, b) {
      final la = _shortVehicleLabel(a);
      final lb = _shortVehicleLabel(b);
      if (la == '2011' && lb != '2011') return -1;
      if (lb == '2011' && la != '2011') return 1;
      if (la == '1410' && lb != '1410') return -1;
      if (lb == '1410' && la != '1410') return 1;
      return a.name.compareTo(b.name);
    });
    return copy;
  }

  @override
  void dispose() {
    _custNameCtrl.dispose();
    _custMobileCtrl.dispose();
    _custVillageCtrl.dispose();
    _agreedRateCtrl.dispose();
    _startReadingCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(bool isMeter) async {
    try {
      final p = await _picker.pickImage(source: ImageSource.camera, imageQuality: 72, maxWidth: 1280);
      if (p != null && mounted) {
        final file = File(p.path);
        setState(() {
          if (isMeter) {
            _meterPhoto = file;
            _scanningMeter = true;
          } else {
            _custPhoto = file;
          }
        });
        if (isMeter) {
          final res = await FuelSlipOcrService.scanSmart(file, mode: 'meter');
          if (mounted) {
            setState(() {
              _scanningMeter = false;
              if (res.meterReading != null && res.meterReading! > 0) {
                _startReadingCtrl.text = res.meterReading!.toString();
              }
            });
          }
        }
      }
    } catch (_) {
      if (mounted) setState(() => _scanningMeter = false);
    }
  }

  Future<void> _startNow() async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    final s = auth.strings;

    final agreed = double.tryParse(_agreedRateCtrl.text.trim());
    final maxRate = _selectedMode == 'per_trip'
        ? _selectedVehicle.defaultTripRate
        : (_selectedMode == 'breaker_hour' && _selectedVehicle.defaultBreakerRate > 0)
            ? _selectedVehicle.defaultBreakerRate
            : _selectedVehicle.defaultHourlyRate;

    if (agreed != null && maxRate > 0 && agreed > maxRate) {
      await VoiceService.speak('तय रेट मालिक के रेट से ज्यादा नहीं हो सकता।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('तय रेट ₹${maxRate.toStringAsFixed(0)} से ज़्यादा नहीं हो सकता!'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
      return;
    }

    // Mandatory Location ON before starting work — if OFF, ask driver to turn it ON first!
    final gpsCheck = await LocationService.checkStatus(requestIfDenied: true);
    if (gpsCheck != GpsStatus.ok) {
      if (mounted) {
        final openNow = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text('📍 लोकेशन चालू करें', style: TextStyle(fontWeight: FontWeight.w900)),
            content: const Text(
              'काम शुरू करने से पहले मोबाइल की लोकेशन (Location) चालू करना ज़रूरी है।',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.darkNavy),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('लोकेशन चालू करें', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
        );
        if (openNow == true) {
          await LocationService.ensureEnabledOrOpenSettings();
        }
      }
      return;
    }

    setState(() => _busy = true);
    final coords = await LocationService.getCurrentCoords();

    String? photoUrl;
    if (_custPhoto != null) {
      try {
        final up = await ApiClient.uploadFile(
          file: _custPhoto!,
          entityType: 'customer',
          entityId: widget.driverId,
          category: 'customer_photo',
        );
        photoUrl = (up['data'] as Map?)?['url']?.toString();
      } catch (_) {}
    }

    String? meterUrl;
    if (_meterPhoto != null) {
      try {
        final up = await ApiClient.uploadFile(
          file: _meterPhoto!,
          entityType: 'vehicle',
          entityId: _selectedVehicle.id,
          category: 'meter_photo',
        );
        meterUrl = (up['data'] as Map?)?['url']?.toString();
      } catch (_) {}
    }

    try {
      final startReading = double.tryParse(_startReadingCtrl.text.trim());
      final res = await ApiClient.post('/timers/start', body: {
        'vehicleId': _selectedVehicle.id,
        'driverId': widget.driverId,
        'partyId': _isWalkInCash ? null : _selectedPartyId,
        'isWalkInCash': _isWalkInCash,
        'billingMode': _selectedMode,
        'workName': _workName,
        if (startReading != null && startReading > 0) 'startReadingHours': startReading,
        if (_custNameCtrl.text.trim().isNotEmpty) 'customerName': _custNameCtrl.text.trim(),
        if (_custVillageCtrl.text.trim().isNotEmpty) 'customerVillage': _custVillageCtrl.text.trim(),
        if (_custMobileCtrl.text.trim().isNotEmpty) 'customerMobile': _custMobileCtrl.text.trim(),
        if (photoUrl != null) 'customerPhotoUrl': photoUrl,
        if (meterUrl != null) 'meterPhotoUrl': meterUrl,
        if (agreed != null && agreed > 0) 'agreedRate': agreed,
        if (coords != null) 'startLat': coords['lat'],
        if (coords != null) 'startLng': coords['lng'],
      });
      final startedMap = res['data'] as Map?;
      if (startedMap != null) {
        await data.setActiveTimerLocal(
          TimerModel.fromJson(Map<String, dynamic>.from(startedMap)),
        );
      }
      try {
        await data.loadTimers();
      } catch (_) {}
      await VoiceService.speak(s.workStartedAudio, language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.workStartedAudio, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            backgroundColor: AppColors.success,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      final errText = e.toString().toLowerCase();
      if (errText.contains('already running') || errText.contains('409')) {
        try {
          await data.loadTimers();
        } catch (_) {}
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('इस गाड़ी का काम पहले से चालू है!'),
              backgroundColor: AppColors.warning,
            ),
          );
          Navigator.pop(context, true);
        }
        return;
      }

      final clientId = OfflineSyncService.generateClientId();
      final nowIso = DateTime.now().toIso8601String();
      final startReading = double.tryParse(_startReadingCtrl.text.trim());
      final offlineTimer = {
        'id': 'offline_$clientId',
        'clientId': clientId,
        'vehicleId': _selectedVehicle.id,
        'vehicleName': _selectedVehicle.name,
        'registrationNo': _selectedVehicle.registrationNo,
        'driverId': widget.driverId,
        'driverName': auth.user?.name ?? '',
        'partyId': _selectedPartyId,
        'billingMode': _selectedMode,
        'workName': _workName,
        if (startReading != null && startReading > 0) 'startReadingHours': startReading,
        'customerName': _custNameCtrl.text.trim().isNotEmpty ? _custNameCtrl.text.trim() : null,
        'customerVillage': _custVillageCtrl.text.trim().isNotEmpty ? _custVillageCtrl.text.trim() : null,
        'customerMobile': _custMobileCtrl.text.trim().isNotEmpty ? _custMobileCtrl.text.trim() : null,
        if (_custPhoto != null) 'localCustomerPhotoPath': _custPhoto!.path,
        if (_meterPhoto != null) 'localMeterPhotoPath': _meterPhoto!.path,
        if (coords != null) 'startLat': coords['lat'],
        if (coords != null) 'startLng': coords['lng'],
        if (coords != null) 'locationHistory': [{'lat': coords['lat'], 'lng': coords['lng'], 'ts': nowIso}],
        'rate': agreed ?? maxRate,
        'maxRate': maxRate,
        'startTime': nowIso,
        'status': 'running',
        'workSlots': [
          {'type': 'work', 'startTime': nowIso},
        ],
      };
      await StorageService.saveActiveDriverTimer(offlineTimer);
      await data.setActiveTimerLocal(TimerModel.fromJson(offlineTimer));
      await VoiceService.speak('${s.workStartedAudio} ऑफलाइन सेव किया गया।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('इंटरनेट नहीं है — काम फोन में सेव हो गया!'),
            backgroundColor: AppColors.warning,
          ),
        );
        Navigator.pop(context, true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final lang = context.watch<AuthProvider>().language;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.darkNavy,
        title: Text(
          'नया काम — स्टेप ${_step + 1} / 3',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Simple 3-step visual progress bar
            LinearProgressIndicator(
              value: (_step + 1) / 3,
              minHeight: 6,
              backgroundColor: AppColors.primaryLight,
              color: AppColors.darkNavy,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_step == 0) ...[
                    if (data.vehicles.isNotEmpty) ...[
                      const Text('गाड़ी नंबर चुनें',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _sortedVehicles(data.vehicles).map((v) {
                          final selected = _selectedVehicle.id == v.id;
                          final isBusy = data.runningTimers.any((t) => t.vehicleId == v.id);
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() => _selectedVehicle = v),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              decoration: BoxDecoration(
                                color: selected ? AppColors.darkNavy : AppColors.card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected
                                      ? AppColors.darkNavy
                                      : isBusy
                                          ? AppColors.warning
                                          : AppColors.border,
                                  width: selected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _shortVehicleLabel(v),
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: selected ? AppColors.primary : AppColors.darkNavy,
                                    ),
                                  ),
                                  Text(
                                    isBusy ? '${v.name} • चालू' : v.name,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? Colors.white70
                                          : isBusy
                                              ? AppColors.warning
                                              : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                    ],
                    const Text('1. ग्राहक की फोटो और नाम',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    const Text('चाहें तो फोटो लें या बोलकर नाम लिखें (या सीधे आगे बढ़ें)',
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    const SizedBox(height: 16),

                    // Giant Customer Camera Button
                    InkWell(
                      onTap: () => _pickPhoto(false),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        height: 120,
                        decoration: BoxDecoration(
                          color: _custPhoto != null ? AppColors.successLight : AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _custPhoto != null ? AppColors.success : AppColors.primaryDark,
                            width: 2,
                          ),
                        ),
                        child: _custPhoto != null
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.file(_custPhoto!, width: 92, height: 92, fit: BoxFit.cover),
                                  ),
                                  const SizedBox(width: 14),
                                  const Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('ग्राहक फोटो सेव ✓',
                                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.success)),
                                      Text('बदलने के लिए फिर दबाएं',
                                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                    ],
                                  ),
                                ],
                              )
                            : const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.camera_alt_rounded, size: 42, color: AppColors.darkNavy),
                                  SizedBox(height: 6),
                                  Text('ग्राहक की फोटो खींचें',
                                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Giant 1-Tap Account Type Switch: Regular Party vs Walk-in Cash (Rokdi)
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            selected: !_isWalkInCash,
                            selectedColor: AppColors.primary,
                            label: const Center(
                              child: Text('👤 पक्का खाता',
                                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppColors.darkNavy)),
                            ),
                            onSelected: (_) => setState(() => _isWalkInCash = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            selected: _isWalkInCash,
                            selectedColor: AppColors.darkNavy,
                            label: Center(
                              child: Text('💵 रोकड़ी (नकद)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                      color: _isWalkInCash ? AppColors.primary : AppColors.darkNavy)),
                            ),
                            onSelected: (_) => setState(() {
                              _isWalkInCash = true;
                              _selectedPartyId = null;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // 1. VILLAGE-FIRST DROPDOWN + VOICE (Zero typing for drivers!)
                    Builder(builder: (_) {
                      final villages = data.parties
                          .map((p) => (p.village ?? '').trim())
                          .where((v) => v.isNotEmpty)
                          .toSet()
                          .toList()
                        ..sort();
                      final villageParties = _selectedVillageFilter == null
                          ? data.parties.where((p) => !p.isWalkIn).toList()
                          : data.parties
                              .where((p) => !p.isWalkIn && (p.village ?? '').trim() == _selectedVillageFilter)
                              .toList();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (villages.isNotEmpty) ...[
                            DropdownButtonFormField<String?>(
                              value: (_selectedVillageFilter != null && villages.contains(_selectedVillageFilter))
                                  ? _selectedVillageFilter
                                  : null,
                              decoration: const InputDecoration(
                                labelText: '1. पहले गाँव चुनें (Dropdown)',
                                prefixIcon: Icon(Icons.location_city_outlined),
                              ),
                              items: [
                                const DropdownMenuItem(value: null, child: Text('सभी गाँव / नया गाँव लिखें')),
                                ...villages.map((v) => DropdownMenuItem(value: v, child: Text(v))),
                              ],
                              onChanged: (v) {
                                setState(() {
                                  _selectedVillageFilter = v;
                                  _selectedPartyId = null;
                                  if (v != null) _custVillageCtrl.text = v;
                                });
                              },
                            ),
                            const SizedBox(height: 10),
                          ],
                          VoiceSearchField(
                            controller: _custVillageCtrl,
                            language: lang,
                            hintText: 'या नया गाँव बोलें / लिखें...',
                            onChanged: (_) {},
                          ),
                          const SizedBox(height: 10),
                          if (!_isWalkInCash && villageParties.isNotEmpty) ...[
                            DropdownButtonFormField<String?>(
                              value: villageParties.any((p) => p.id == _selectedPartyId) ? _selectedPartyId : null,
                              decoration: const InputDecoration(
                                labelText: '2. पुराना ग्राहक चुनें (Dropdown)',
                                prefixIcon: Icon(Icons.people_outline),
                              ),
                              items: [
                                const DropdownMenuItem(value: null, child: Text('-- नया ग्राहक जोड़ें --')),
                                ...villageParties.map((p) => DropdownMenuItem(
                                      value: p.id,
                                      child: Text(p.displayLabel, overflow: TextOverflow.ellipsis),
                                    )),
                              ],
                              onChanged: (v) {
                                setState(() {
                                  _selectedPartyId = v;
                                  if (v != null) {
                                    final picked = villageParties.firstWhere((p) => p.id == v);
                                    _custNameCtrl.text = picked.name;
                                    if (picked.mobile != null && picked.mobile!.isNotEmpty) {
                                      _custMobileCtrl.text = picked.mobile!;
                                    }
                                    if (picked.village != null && picked.village!.isNotEmpty) {
                                      _custVillageCtrl.text = picked.village!;
                                    }
                                  }
                                });
                              },
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      );
                    }),

                    VoiceSearchField(
                      controller: _custNameCtrl,
                      language: lang,
                      hintText: _isWalkInCash ? 'रोकड़ी ग्राहक का नाम बोलें...' : 'या नए ग्राहक का नाम बोलें...',
                      onChanged: (_) {},
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: _custMobileCtrl,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      decoration: const InputDecoration(
                        labelText: 'ग्राहक मोबाइल नंबर (optional)',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                  ] else if (_step == 1) ...[
                    const Text('2. काम का प्रकार और गाँव',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 14),

                    // Giant Visual Work Mode Cards
                    ..._workPresets.map((opt) {
                      final sel = _selectedMode == opt.$1;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          color: sel ? AppColors.primary : AppColors.card,
                          borderColor: sel ? AppColors.darkNavy : AppColors.border,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                          onTap: () => setState(() {
                            _selectedMode = opt.$1;
                            _workName = opt.$2;
                          }),
                          child: Row(
                            children: [
                              Icon(opt.$3, size: 32, color: AppColors.darkNavy),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  opt.$2,
                                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                                ),
                              ),
                              if (sel) const Icon(Icons.check_circle, color: AppColors.darkNavy, size: 28),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 10),

                    VoiceSearchField(
                      controller: _custVillageCtrl,
                      language: lang,
                      hintText: 'गाँव का नाम बोलें या लिखें (optional)',
                      onChanged: (_) {},
                    ),
                    const SizedBox(height: 12),

                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 56)),
                      icon: Icon(
                        _meterPhoto != null ? Icons.check_circle : Icons.speed,
                        color: _meterPhoto != null ? AppColors.success : AppColors.darkNavy,
                        size: 26,
                      ),
                      label: Text(
                        _scanningMeter
                            ? 'मीटर रीडिंग पढ़ रहा है...'
                            : (_meterPhoto != null ? 'मीटर फोटो सेव ✓ (रीडिंग ऑटो)' : 'मीटर की फोटो लें (ऑटो रीडिंग)'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      onPressed: _scanningMeter ? null : () => _pickPhoto(true),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _startReadingCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      decoration: const InputDecoration(
                        labelText: 'शुरुआती मीटर रीडिंग (जैसे: 5717.7 — 10 पॉइंट सिस्टम)',
                        prefixIcon: Icon(Icons.av_timer),
                      ),
                    ),
                  ] else ...[
                    const Text('3. काम शुरू करें!',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),

                    AppCard(
                      color: AppColors.primaryLight,
                      borderColor: AppColors.primaryDark,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('गाड़ी: ${_selectedVehicle.name} (${_selectedVehicle.registrationNo})',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Text('काम: $_workName', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          if (_custNameCtrl.text.trim().isNotEmpty)
                            Text('ग्राहक: ${_custNameCtrl.text.trim()}', style: const TextStyle(fontSize: 15)),
                          if (_custVillageCtrl.text.trim().isNotEmpty)
                            Text('गाँव: ${_custVillageCtrl.text.trim()}', style: const TextStyle(fontSize: 15)),
                          if (_custPhoto != null)
                            const Text('ग्राहक फोटो: सेव ✓',
                                style: TextStyle(fontSize: 13, color: AppColors.success, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    TextField(
                      controller: _agreedRateCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      decoration: const InputDecoration(
                        labelText: 'तय रेट — अगर कम रेट तय हुआ हो (optional)',
                        prefixIcon: Icon(Icons.tune),
                      ),
                    ),
                    const SizedBox(height: 20),

                    SizedBox(
                      height: 92,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        icon: _busy
                            ? const SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
                              )
                            : const Icon(Icons.play_arrow_rounded, size: 42),
                        label: const Text(
                          'काम शुरू करें (START)',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                        ),
                        onPressed: _busy ? null : _startNow,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Bottom Navigation Buttons (Back / Next)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 54)),
                        icon: const Icon(Icons.arrow_back),
                        label: const Text('पीछे', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        onPressed: () => setState(() => _step--),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  if (_step < 2)
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.darkNavy,
                          foregroundColor: AppColors.primary,
                          minimumSize: const Size(0, 54),
                        ),
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('आगे बढ़ें', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                        onPressed: () => setState(() => _step++),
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
}
