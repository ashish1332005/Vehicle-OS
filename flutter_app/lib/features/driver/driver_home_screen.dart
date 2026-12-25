import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/location_service.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/timer_model.dart';

/// Ultra-simple, icon-first, voice-assisted Home Screen designed for
/// JCB / Tractor / Dumper drivers with limited or no reading skills.
/// Philosophy: Open -> Tap BIG GREEN START -> Work -> Tap BIG RED STOP.
class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  Timer? _ticker;
  Timer? _gpsPingTicker;
  Duration _elapsed = Duration.zero;
  bool _busy = false;
  bool _isOnline = true;
  int _offlinePending = 0;
  String? _selectedPartyId;
  String _selectedMode = 'per_hour';
  final _custNameCtrl = TextEditingController();
  final _custVillageCtrl = TextEditingController();
  final _workNameCtrl = TextEditingController();
  final _custMobileCtrl = TextEditingController();
  final _agreedRateCtrl = TextEditingController();
  final _picker = ImagePicker();
  File? _custPhoto;
  File? _meterPhoto;

  @override
  void initState() {
    super.initState();
    _checkOffline();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _updateElapsed());
    // Send live GPS location to Admin Map every 30 seconds while machine is running
    _gpsPingTicker = Timer.periodic(const Duration(seconds: 30), (_) => _sendLiveGpsPing());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _gpsPingTicker?.cancel();
    _custNameCtrl.dispose();
    _custVillageCtrl.dispose();
    _workNameCtrl.dispose();
    _custMobileCtrl.dispose();
    _agreedRateCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendLiveGpsPing() async {
    if (!mounted) return;
    final data = context.read<AppDataProvider>();
    final driverId = context.read<AuthProvider>().user?.driverId;
    final active = _myActiveTimer(data, driverId);
    if (active == null) return;
    final coords = await LocationService.getCurrentCoords();
    if (coords == null) return;
    try {
      await ApiClient.patch('/timers/${active.id}/location', body: {
        'lat': coords['lat'],
        'lng': coords['lng'],
      });
    } catch (_) {}
  }

  Future<void> _checkOffline() async {
    final cnt = await OfflineSyncService.pendingCount();
    if (mounted) setState(() => _offlinePending = cnt);
  }

  TimerModel? _myActiveTimer(AppDataProvider data, String? driverId) {
    final running = data.runningTimers;
    if (running.isEmpty) return null;
    if (driverId != null && driverId.isNotEmpty) {
      final matches = running.where((t) => t.driverId == driverId);
      return matches.isEmpty ? null : matches.first;
    }
    return running.first;
  }

  void _updateElapsed() {
    if (!mounted) return;
    final data = context.read<AppDataProvider>();
    final driverId = context.read<AuthProvider>().user?.driverId;
    final active = _myActiveTimer(data, driverId);
    if (active == null) {
      if (_elapsed != Duration.zero) setState(() => _elapsed = Duration.zero);
      return;
    }
    final start = DateTime.tryParse(active.startTime);
    if (start != null) {
      setState(() => _elapsed = DateTime.now().difference(start));
    }
  }

  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Future<void> _speakHelp(bool isRunning) async {
    final lang = context.read<AuthProvider>().language;
    final msg = isRunning
        ? 'मशीन चालू है। काम खत्म होने पर बड़ा लाल बटन दबाएं।'
        : 'मशीन बंद है। काम शुरू करने के लिए बड़ा हरा बटन दबाएं।';
    await VoiceService.speak(msg, language: lang);
  }

  dynamic _resolveAssignedVehicle(AppDataProvider data, String? driverId) {
    if (data.vehicles.isEmpty) return null;
    if (driverId != null && driverId.isNotEmpty) {
      final dMatches = data.drivers.where((d) => d.id == driverId);
      if (dMatches.isNotEmpty && dMatches.first.assignedVehicleId != null) {
        final vMatches = data.vehicles.where((v) => v.id == dMatches.first.assignedVehicleId);
        if (vMatches.isNotEmpty) return vMatches.first;
      }
    }
    return data.vehicles.first;
  }

  String _todayISTStr() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final y = now.year.toString();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _handleStart() async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    final s = auth.strings;
    final driverId = auth.user?.driverId ?? (data.drivers.isNotEmpty ? data.drivers.first.id : null);
    final vehicle = _resolveAssignedVehicle(data, driverId);
    if (vehicle == null || driverId == null) {
      await VoiceService.speak('वाहन नहीं मिला। मालिक को फोन करें।', language: auth.language);
      return;
    }

    final agreedCheck = double.tryParse(_agreedRateCtrl.text.trim());
    final maxRate = _selectedMode == 'per_trip'
        ? (vehicle.defaultTripRate as num).toDouble()
        : (vehicle.defaultHourlyRate as num).toDouble();
    if (agreedCheck != null && maxRate > 0 && agreedCheck > maxRate) {
      await VoiceService.speak('तय रेट मालिक के अधिकतम रेट से ज्यादा नहीं हो सकता।', language: auth.language);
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

    setState(() => _busy = true);
    final coords = await LocationService.getCurrentCoords();
    String? photoUrl;
    if (_custPhoto != null) {
      try {
        final up = await ApiClient.uploadFile(
          file: _custPhoto!,
          entityType: 'customer',
          entityId: driverId,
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
          entityId: vehicle.id,
          category: 'meter_photo',
        );
        meterUrl = (up['data'] as Map?)?['url']?.toString();
      } catch (_) {}
    }
    try {
      final agreed = double.tryParse(_agreedRateCtrl.text.trim());
      await ApiClient.post('/timers/start', body: {
        'vehicleId': vehicle.id,
        'driverId': driverId,
        'partyId': _selectedPartyId,
        'billingMode': _selectedMode,
        if (_custNameCtrl.text.trim().isNotEmpty) 'customerName': _custNameCtrl.text.trim(),
        if (_custVillageCtrl.text.trim().isNotEmpty) 'customerVillage': _custVillageCtrl.text.trim(),
        if (_workNameCtrl.text.trim().isNotEmpty) 'workName': _workNameCtrl.text.trim(),
        if (_custMobileCtrl.text.trim().isNotEmpty) 'customerMobile': _custMobileCtrl.text.trim(),
        if (photoUrl != null) 'customerPhotoUrl': photoUrl,
        if (meterUrl != null) 'meterPhotoUrl': meterUrl,
        if (agreed != null && agreed > 0) 'agreedRate': agreed,
        if (coords != null) 'startLat': coords['lat'],
        if (coords != null) 'startLng': coords['lng'],
      });
      _custNameCtrl.clear();
      _custVillageCtrl.clear();
      _workNameCtrl.clear();
      _custMobileCtrl.clear();
      _agreedRateCtrl.clear();
      if (mounted) {
        setState(() {
          _custPhoto = null;
          _meterPhoto = null;
        });
      }
      setState(() => _isOnline = true);
      await data.loadTimers();
      await VoiceService.speak(s.workStartedAudio, language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.workStartedAudio, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (_) {
      final offlineTimer = {
        'clientId': OfflineSyncService.generateClientId(),
        'vehicleId': vehicle.id,
        'driverId': driverId,
        'startTime': DateTime.now().toIso8601String(),
      };
      await StorageService.saveActiveDriverTimer(offlineTimer);
      setState(() => _isOnline = false);
      await VoiceService.speak('${s.workStartedAudio} ऑफलाइन सेव किया गया।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('इंटरनेट नहीं है — काम फोन में सेव हो गया!'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handlePause(TimerModel active) async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/${active.id}/pause');
      await data.loadTimers();
      await VoiceService.speak('ब्रेक शुरू हो गया है। काम फिर शुरू करने पर हरा बटन दबाएं।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ब्रेक चालू हो गया (बिल समय रुका है)'), backgroundColor: AppColors.warning),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleResume(TimerModel active) async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/${active.id}/resume');
      await data.loadTimers();
      await VoiceService.speak('काम फिर से शुरू हो गया है।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ब्रेक खत्म — काम फिर से चालू!'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleStop(TimerModel active) async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    final s = auth.strings;

    // Guard accidental < 1 minute click on hourly mode
    if (active.billingMode != 'per_trip' && _elapsed.inMinutes < 1) {
      final confirmShort = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('1 मिनट से कम समय!'),
          content: const Text('काम को अभी 1 मिनट भी नहीं हुआ है। ₹0 बिल बनेगा। क्या वाकई बंद करना है?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('नहीं, चालू रखें')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('हाँ, बंद करें'),
            ),
          ],
        ),
      );
      if (confirmShort != true) return;
    }

    setState(() => _busy = true);
    final coords = await LocationService.getCurrentCoords();
    try {
      await ApiClient.post('/timers/${active.id}/stop', body: {
        'autoCreateRent': true,
        if (coords != null) 'endLat': coords['lat'],
        if (coords != null) 'endLng': coords['lng'],
      });
      await data.loadTimers();
      await VoiceService.speak(s.workCompletedAudio, language: auth.language);
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle, color: AppColors.success, size: 88),
                const SizedBox(height: 12),
                Text(
                  s.workCompletedTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  _formatDuration(_elapsed),
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
                ),
              ],
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  minimumSize: const Size(double.infinity, 56),
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ठीक है', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      await VoiceService.speak('काम बंद नहीं हुआ। दोबारा कोशिश करें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final data = context.watch<AppDataProvider>();
    final s = auth.strings;
    final user = auth.user;

    final activeTimer = _myActiveTimer(data, user?.driverId);
    final isRunning = activeTimer != null;
    final assignedVehicle = _resolveAssignedVehicle(data, user?.driverId);
    final todayIST = _todayISTStr();
    final completedToday = data.timers.where((t) {
      if (t.isRunning) return false;
      final dt = DateTime.tryParse(t.startTime);
      if (dt == null) return false;
      final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
      final dStr = '${ist.year}-${ist.month.toString().padLeft(2, '0')}-${ist.day.toString().padLeft(2, '0')}';
      final sameDriver = user?.driverId == null || t.driverId == user!.driverId;
      return dStr == todayIST && sameDriver;
    }).toList();
    final totalMinutes = completedToday.fold<int>(
        0, (sum, t) => sum + (t.durationMinutes ?? ((t.durationHours ?? 0) * 60).round()));
    final todayFormatted = '${totalMinutes ~/ 60}:${(totalMinutes % 60).toString().padLeft(2, '0')}';
    final totalTrips = completedToday.fold<int>(0, (sum, t) => sum + t.tripsCount);

    return RefreshIndicator(
      onRefresh: () async {
        await data.loadAll();
        await _checkOffline();
      },
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        children: [
          // Top Visual Identity Card + Audio Help Button
          AppCard(
            color: isRunning ? AppColors.successLight : AppColors.card,
            borderColor: isRunning ? AppColors.success : AppColors.border,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: isRunning ? AppColors.success : AppColors.darkNavy,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.agriculture, color: Colors.white, size: 32),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assignedVehicle?.name ?? 'वाहन तैयार',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        assignedVehicle?.registrationNo ?? (user?.name ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _isOnline ? StatusBadge.success(s.online) : StatusBadge.warning(s.offline),
                        ],
                      ),
                    ],
                  ),
                ),
                // Speak-aloud Help Icon for non-reading drivers
                Material(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _speakHelp(isRunning),
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.volume_up_rounded, color: AppColors.primary, size: 30),
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (_offlinePending > 0) ...[
            const SizedBox(height: 10),
            AppCard(
              color: AppColors.warningLight,
              onTap: () async {
                final ok = await OfflineSyncService.syncNow();
                if (ok) await _checkOffline();
              },
              child: Row(
                children: [
                  const Icon(Icons.cloud_upload, color: Color(0xFFB45309), size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$_offlinePending एंट्री भेजना बाकी — यहाँ दबाएं',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Live Big Clock when Running
          if (isRunning) ...[
            AppCard(
              color: AppColors.darkNavy,
              borderColor: AppColors.success,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        s.runningTime,
                        style: const TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    child: Text(
                      _formatDuration(_elapsed),
                      style: const TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Optional Quick Party & Mode selector before START
          if (!isRunning) ...[
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String?>(
                    value: _selectedPartyId,
                    decoration: const InputDecoration(
                      labelText: 'ग्राहक / पार्टी (वैकल्पिक)',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('बाद में चुनें')),
                      ...data.parties.map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(p.displayLabel, overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => setState(() => _selectedPartyId = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final opt in const [
                        ('per_hour', 'JCB घंटा'),
                        ('breaker_hour', 'ब्रेकर'),
                        ('per_trip', 'फेरा'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: ChoiceChip(
                              label: Text(opt.$2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                              selected: _selectedMode == opt.$1,
                              selectedColor: AppColors.primary,
                              labelStyle: TextStyle(color: _selectedMode == opt.$1 ? Colors.white : AppColors.text),
                              onSelected: (_) => setState(() => _selectedMode = opt.$1),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _custMobileCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'ग्राहक मोबाइल (optional)',
                            prefixIcon: Icon(Icons.phone_outlined, size: 18),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                        icon: Icon(
                          _custPhoto != null ? Icons.check_circle : Icons.camera_alt_outlined,
                          color: _custPhoto != null ? AppColors.success : AppColors.darkNavy,
                        ),
                        label: Text(_custPhoto != null ? 'फोटो OK' : 'ग्राहक फोटो', style: const TextStyle(fontSize: 12)),
                        onPressed: () async {
                          final p = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1024);
                          if (p != null && mounted) setState(() => _custPhoto = File(p.path));
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _custVillageCtrl,
                          decoration: const InputDecoration(
                            labelText: 'गाँव (optional)',
                            prefixIcon: Icon(Icons.location_city_outlined, size: 18),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _workNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'कार्य का नाम (optional)',
                            prefixIcon: Icon(Icons.work_outline, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
                    icon: Icon(
                      _meterPhoto != null ? Icons.check_circle : Icons.speed,
                      color: _meterPhoto != null ? AppColors.success : AppColors.darkNavy,
                    ),
                    label: Text(
                      _meterPhoto != null ? 'मीटर फोटो OK' : 'मीटर की फोटो लें (optional)',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () async {
                      final p = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1024);
                      if (p != null && mounted) setState(() => _meterPhoto = File(p.path));
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _agreedRateCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'तय रेट (कम रेट हो तो लिखें, optional)',
                      prefixIcon: Icon(Icons.tune, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // EXTRA-LARGE GREEN START BUTTON (112px tall!)
          if (!isRunning) ...[
            _MegaDriverButton(
              label: s.startWork,
              subLabel: '▶ START',
              icon: Icons.play_arrow_rounded,
              color: AppColors.success,
              enabled: true,
              loading: _busy,
              onPressed: _handleStart,
            ),
            const SizedBox(height: 14),
          ],

          // PAUSE (BREAK) / RESUME BUTTON WHEN ACTIVE
          if (activeTimer != null) ...[
            _MegaDriverButton(
              label: activeTimer.isPaused ? 'ब्रेक खत्म / फिर शुरू' : 'ब्रेक लें (खाना / चाय)',
              subLabel: activeTimer.isPaused ? '▶ RESUME' : '⏸ PAUSE BREAK',
              icon: activeTimer.isPaused ? Icons.play_circle_filled : Icons.pause_circle_filled,
              color: activeTimer.isPaused ? AppColors.success : AppColors.warning,
              enabled: true,
              loading: _busy,
              onPressed: () => activeTimer.isPaused ? _handleResume(activeTimer) : _handlePause(activeTimer),
            ),
            const SizedBox(height: 14),
          ],

          // EXTRA-LARGE RED STOP BUTTON (112px tall!)
          _MegaDriverButton(
            label: s.stopWork,
            subLabel: '■ STOP',
            icon: Icons.stop_rounded,
            color: AppColors.danger,
            enabled: activeTimer != null,
            loading: _busy && activeTimer != null,
            onPressed: activeTimer != null ? () => _handleStop(activeTimer) : null,
          ),

          const SizedBox(height: 20),

          // Simple Visual Summary Cards (Giant Numbers + Icons)
          Row(
            children: [
              Expanded(
                child: AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
                  child: Column(
                    children: [
                      const Icon(Icons.timer_rounded, color: AppColors.primary, size: 36),
                      const SizedBox(height: 4),
                      FittedBox(
                        child: Text(
                          todayFormatted,
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
                        ),
                      ),
                      Text(
                        s.todayHours,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
                  child: Column(
                    children: [
                      const Icon(Icons.local_shipping_rounded, color: AppColors.warning, size: 36),
                      const SizedBox(height: 4),
                      FittedBox(
                        child: Text(
                          '$totalTrips',
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
                        ),
                      ),
                      Text(
                        s.todayTrips,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // One-tap Call Owner Help Button
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 58),
              side: const BorderSide(color: AppColors.primary, width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.call, color: AppColors.primary, size: 26),
            label: const Text(
              'मालिक को फोन करें (Call Owner)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
            onPressed: () async {
              final uri = Uri.parse('tel:9521066616');
              await launchUrl(uri);
            },
          ),
        ],
      ),
    );
  }
}

class _MegaDriverButton extends StatelessWidget {
  final String label;
  final String subLabel;
  final IconData icon;
  final Color color;
  final bool enabled;
  final bool loading;
  final VoidCallback? onPressed;

  const _MegaDriverButton({
    required this.label,
    required this.subLabel,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.loading,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 112,
      child: ElevatedButton(
        onPressed: (enabled && !loading) ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: color.withValues(alpha: 0.28),
          disabledForegroundColor: Colors.white70,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          elevation: enabled ? 2 : 0,
        ),
        child: loading
            ? const SizedBox(
                width: 34,
                height: 34,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3.5),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 44, color: Colors.white),
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          subLabel,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.1,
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
