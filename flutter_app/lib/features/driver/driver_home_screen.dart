import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/fuel_slip_ocr_service.dart';
import '../../core/services/location_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/timer_model.dart';
import '../../models/vehicle_model.dart';
import 'driver_bill_settlement_screen.dart';
import 'start_work_wizard_screen.dart';

/// Clean, Calm, Real-Time Driver Home Screen:
/// - ZERO typing clutter on Home (1 GIANT button opens 3-step voice/camera wizard)
/// - Live Work Clock FREEZES during Break; separate Break Clock ticks live!
/// - Real-time IST Start / Break / Resume / Stop timestamps visible right on Home
/// - Pull-to-refresh uses loadForDriver() (zero 403 error) & STOP resets clock instantly!
class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> with WidgetsBindingObserver {
  Timer? _ticker;
  Timer? _gpsPingTicker;
  DateTime _now = DateTime.now();
  bool _busy = false;
  bool _isOnline = true;
  int _offlinePending = 0;
  GpsStatus _gpsStatus = GpsStatus.ok;
  DateTime? _lastGpsPingAt;
  bool _gpsPinging = false;
  String? _selectedVehicleId;
  String? _lastSyncedTimerId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkOffline();
    OfflineSyncService.startAutoSyncListener(onSynced: () {
      if (!mounted) return;
      _checkOffline();
      context.read<AppDataProvider>().loadForDriver();
    });
    NotificationService.onDriverAction = _handleNotificationAction;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await NotificationService.init();
      await context.read<AppDataProvider>().restoreCachedActiveTimer();
      // Auto-request Location permission right after driver logs in (no red tracking banner!)
      await LocationService.checkStatus(requestIfDenied: true);
      // Silently cache Owner UPI ID & Business Name at login so QR works 100% even offline!
      ApiClient.get('/settings').then((sRes) async {
        final d = (sRes['data'] as Map?) ?? {};
        final uId = d['upi_id']?.toString().trim() ?? '';
        if (uId.isNotEmpty) {
          await StorageService.saveBusinessCache({
            'businessName': d['business_name']?.toString().trim() ?? 'Shree Ganesh Earthmovers',
            'upiId': uId,
            'upiName': d['upi_name']?.toString().trim() ?? d['business_name']?.toString().trim() ?? '',
          });
        }
      }).catchError((_) {});
      await _checkGpsStatus();
      await _syncBackgroundGpsAndBanner();
      await _sendLiveGpsPing();
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _gpsPingTicker = Timer.periodic(const Duration(seconds: 12), (_) async {
      if (!mounted) return;
      final data = context.read<AppDataProvider>();
      final driverId = context.read<AuthProvider>().user?.driverId;
      if (_myActiveTimer(data, driverId) == null) {
        // Silently check if Admin started a timer remotely for this driver!
        try {
          await data.loadTimers();
        } catch (_) {}
      }
      await _sendLiveGpsPing();
    });
  }

  @override
  void dispose() {
    if (NotificationService.onDriverAction == _handleNotificationAction) {
      NotificationService.onDriverAction = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _gpsPingTicker?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _checkGpsStatus();
      // Refresh vehicles, parties & timers so newly added vehicles / renamed parties appear immediately!
      context.read<AppDataProvider>().loadForDriver().then((_) => _syncBackgroundGpsAndBanner()).catchError((_) {});
      _sendLiveGpsPing();
    }
  }

  void _handleNotificationAction(String actionId, String? timerId) {
    if (!mounted || _busy) return;
    final data = context.read<AppDataProvider>();
    final driverId = context.read<AuthProvider>().user?.driverId;
    final active = _myActiveTimer(data, driverId);
    if (active == null) return;
    if (actionId == 'toggle_break') {
      if (active.isPaused) {
        _handleResume(active);
      } else {
        _confirmPocketAction(
          title: '⏸️ ब्रेक चालू करें?',
          voicePrompt: 'क्या काम रोककर ब्रेक शुरू करना है?',
          confirmText: 'हाँ, ब्रेक लें',
          confirmColor: AppColors.warning,
        ).then((ok) {
          if (ok && mounted) _handlePause(active);
        });
      }
    } else if (actionId == 'stop_work') {
      _confirmPocketAction(
        title: '⏹️ काम बंद करें?',
        voicePrompt: 'क्या काम पूरा हो गया है? काम बंद करके बिल स्क्रीन खुलेगी।',
        confirmText: 'हाँ, काम बंद करें',
        confirmColor: AppColors.danger,
      ).then((ok) {
        if (ok && mounted) _handleStop(active);
      });
    }
  }

  Future<void> _sendCoordsThrottled(String timerId, double lat, double lng) async {
    final now = DateTime.now();
    if (_lastGpsPingAt != null && now.difference(_lastGpsPingAt!).inSeconds < 5) return;
    if (timerId.startsWith('offline_')) {
      final raw = await StorageService.getActiveDriverTimer();
      if (raw != null) {
        final hist = List<dynamic>.from(raw['locationHistory'] as List<dynamic>? ?? []);
        hist.add({'lat': lat, 'lng': lng, 'ts': now.toIso8601String()});
        raw['locationHistory'] = hist;
        raw['endLat'] = lat;
        raw['endLng'] = lng;
        raw['lastPingAt'] = now.toIso8601String();
        await StorageService.saveActiveDriverTimer(raw);
        if (mounted) setState(() => _lastGpsPingAt = now);
      }
      return;
    }
    try {
      await ApiClient.patch('/timers/$timerId/location', body: {'lat': lat, 'lng': lng});
      if (mounted) {
        setState(() {
          _lastGpsPingAt = DateTime.now();
          _isOnline = true;
        });
      }
    } catch (_) {}
  }

  Future<void> _syncBackgroundGpsAndBanner() async {
    if (!mounted) return;
    final data = context.read<AppDataProvider>();
    final driverId = context.read<AuthProvider>().user?.driverId;
    final active = _myActiveTimer(data, driverId);
    if (active != null && active.isActive) {
      await NotificationService.showDriverWorkBanner(active);
      await LocationService.startBackgroundTracking(
        timerId: active.id,
        vehicleName: active.vehicleName,
        onPosition: (lat, lng) => _sendCoordsThrottled(active.id, lat, lng),
      );
    } else {
      await LocationService.stopBackgroundTracking();
      await NotificationService.clearDriverWorkBanner();
    }
  }

  Future<void> _checkGpsStatus() async {
    final st = await LocationService.checkStatus(requestIfDenied: false);
    if (mounted) setState(() => _gpsStatus = st);
  }

  Future<void> _sendLiveGpsPing() async {
    if (!mounted || _gpsPinging) return;
    final data = context.read<AppDataProvider>();
    final driverId = context.read<AuthProvider>().user?.driverId;
    final active = _myActiveTimer(data, driverId);
    if (active == null || !active.isActive) return;

    _gpsPinging = true;
    try {
      final status = await LocationService.checkStatus(requestIfDenied: false);
      if (mounted) setState(() => _gpsStatus = status);
      if (status != GpsStatus.ok) return;

      final coords = await LocationService.getCurrentCoords(requestPermission: false);
      if (coords == null) return;
      if (active.id.startsWith('offline_')) {
        // Store GPS breadcrumb locally with original timestamp so Admin sees exact 8:00 AM route once synced!
        final raw = await StorageService.getActiveDriverTimer();
        if (raw != null) {
          final hist = List<dynamic>.from(raw['locationHistory'] as List<dynamic>? ?? []);
          hist.add({'lat': coords['lat'], 'lng': coords['lng'], 'ts': DateTime.now().toIso8601String()});
          raw['locationHistory'] = hist;
          raw['endLat'] = coords['lat'];
          raw['endLng'] = coords['lng'];
          raw['lastPingAt'] = DateTime.now().toIso8601String();
          await StorageService.saveActiveDriverTimer(raw);
          if (mounted) setState(() => _lastGpsPingAt = DateTime.now());
        }
        return;
      }
      await ApiClient.patch('/timers/${active.id}/location', body: {
        'lat': coords['lat'],
        'lng': coords['lng'],
      });
      if (mounted) {
        setState(() {
          _lastGpsPingAt = DateTime.now();
          _isOnline = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isOnline = false);
    } finally {
      _gpsPinging = false;
    }
  }

  Future<void> _checkOffline() async {
    final cnt = await OfflineSyncService.pendingCount();
    if (mounted) setState(() => _offlinePending = cnt);
  }

  TimerModel? _myActiveTimer(AppDataProvider data, String? driverId) {
    final running = data.runningTimers;
    if (running.isNotEmpty) {
      if (driverId != null && driverId.isNotEmpty) {
        final matches = running.where((t) => t.driverId == driverId);
        if (matches.isNotEmpty) return matches.first;
      } else {
        return running.first;
      }
    }
    final cached = data.cachedActiveTimer;
    if (cached != null && cached.isActive) {
      if (driverId == null || driverId.isEmpty || cached.driverId == driverId) {
        return cached;
      }
    }
    return null;
  }

  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  String _todayISTStr() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String _formatMinutesOnly(Duration d) {
    final totalMins = d.inMinutes;
    final h = totalMins ~/ 60;
    final m = totalMins % 60;
    if (h <= 0) return '$m मिनट';
    if (m == 0) return '$h घं';
    return '$h घं $m मि';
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

  Future<bool> _confirmPocketAction({
    required String title,
    required String voicePrompt,
    required String confirmText,
    required Color confirmColor,
  }) async {
    final lang = context.read<AuthProvider>().language;
    VoiceService.speak(voicePrompt, language: lang);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        content: const Text(
          'जेब में गलती से बटन दबने से बचाने के लिए कृपया कन्फ़र्म करें।',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('❌ नहीं', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: confirmColor,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 52),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text('✅ $confirmText', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return ok == true;
  }

  VehicleModel? _resolveAssignedVehicle(AppDataProvider data, String? driverId) {
    final ordered = _sortedVehicles(data.vehicles);
    if (ordered.isEmpty) return null;
    if (_selectedVehicleId != null) {
      final sel = ordered.where((v) => v.id == _selectedVehicleId);
      if (sel.isNotEmpty) return sel.first;
    }
    if (driverId != null && driverId.isNotEmpty) {
      final dMatches = data.drivers.where((d) => d.id == driverId);
      if (dMatches.isNotEmpty && dMatches.first.assignedVehicleId != null) {
        final vMatches = ordered.where((v) => v.id == dMatches.first.assignedVehicleId);
        if (vMatches.isNotEmpty) return vMatches.first;
      }
    }
    return ordered.first;
  }

  Future<void> _speakHelp(TimerModel? active) async {
    final lang = context.read<AuthProvider>().language;
    final msg = active == null
        ? 'मशीन बंद है। नया काम शुरू करने के लिए बड़ा हरा बटन दबाएं।'
        : active.isPaused
            ? 'अभी ब्रेक चालू है। काम फिर से शुरू करने के लिए हरा बटन दबाएं।'
            : 'मशीन चालू है। खाने के ब्रेक के लिए पीला बटन और काम खत्म होने पर लाल बटन दबाएं।';
    await VoiceService.speak(msg, language: lang);
  }

  Future<void> _openDailyMeterPhotoSheet(VehicleModel? vehicle) async {
    if (vehicle == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('कृपया पहले गाड़ी चुनें'), backgroundColor: AppColors.warning),
      );
      return;
    }
    final picker = ImagePicker();
    final readingCtrl = TextEditingController(
      text: vehicle.currentHours > 0 ? vehicle.currentHours.toStringAsFixed(1) : '',
    );
    String readingType = DateTime.now().hour < 14 ? 'opening' : 'closing';
    Uint8List? photoBytes;
    String? photoName;
    bool scanning = false;
    bool saving = false;
    String? ocrHint;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 14,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('📸 दैनिक मीटर फोटो — ${vehicle.name}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('🌅 सुबह शुरू', style: TextStyle(fontWeight: FontWeight.w800))),
                          selected: readingType == 'opening',
                          selectedColor: AppColors.darkNavy,
                          labelStyle: TextStyle(color: readingType == 'opening' ? AppColors.primary : AppColors.darkNavy),
                          onSelected: (_) => setD(() => readingType = 'opening'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('🌇 शाम बंद', style: TextStyle(fontWeight: FontWeight.w800))),
                          selected: readingType == 'closing',
                          selectedColor: AppColors.darkNavy,
                          labelStyle: TextStyle(color: readingType == 'closing' ? AppColors.primary : AppColors.darkNavy),
                          onSelected: (_) => setD(() => readingType = 'closing'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.darkNavy,
                      foregroundColor: AppColors.primary,
                      minimumSize: const Size(double.infinity, 50),
                    ),
                    icon: const Icon(Icons.camera_alt, size: 22),
                    label: Text(
                      photoBytes == null ? '📷 मीटर का फोटो लें (ऑटो रीडिंग)' : '📷 दुबारा फोटो लें',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                    onPressed: scanning
                        ? null
                        : () async {
                            final x = await picker.pickImage(source: ImageSource.camera, imageQuality: 75, maxWidth: 1280);
                            if (x == null) return;
                            final bytes = await x.readAsBytes();
                            setD(() {
                              photoBytes = bytes;
                              photoName = x.name.isNotEmpty ? x.name : 'meter.jpg';
                              scanning = !kIsWeb;
                              ocrHint = null;
                            });
                            if (!kIsWeb) {
                              try {
                                final res = await FuelSlipOcrService.scanSmart(File(x.path), mode: 'meter');
                                setD(() {
                                  if (res.meterReading != null && res.meterReading! > 0) {
                                    readingCtrl.text = res.meterReading!.toStringAsFixed(1);
                                    ocrHint = '✨ मीटर से रीडिंग ${res.meterReading!.toStringAsFixed(1)} घंटे अपने-आप भर गई — कृपया जांच लें!';
                                  } else {
                                    ocrHint = 'फोटो जुड़ गई है — कृपया मीटर के घंटे नीचे लिखें।';
                                  }
                                });
                              } catch (_) {
                                setD(() => ocrHint = 'फोटो जुड़ गई है — कृपया मीटर के घंटे नीचे लिखें।');
                              } finally {
                                setD(() => scanning = false);
                              }
                            }
                          },
                  ),
                  if (scanning) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(minHeight: 3),
                    const SizedBox(height: 4),
                    const Text('मीटर नंबर पढ़ा जा रहा है...', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ],
                  if (photoBytes != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(photoBytes!, height: 120, width: double.infinity, fit: BoxFit.cover),
                    ),
                  ],
                  if (ocrHint != null) ...[
                    const SizedBox(height: 6),
                    Text(ocrHint!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success)),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: readingCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    decoration: const InputDecoration(
                      labelText: 'मीटर रीडिंग (घंटे — जैसे 5420.5) *',
                      prefixIcon: Icon(Icons.speed),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.darkNavy,
                      minimumSize: const Size(double.infinity, 52),
                    ),
                    icon: saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_circle_outline),
                    label: Text(
                      saving ? 'सेव हो रहा है...' : 'मीटर फोटो व रीडिंग सेव करें ✓',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                    onPressed: saving
                        ? null
                        : () async {
                            final hrs = double.tryParse(readingCtrl.text.trim()) ?? -1;
                            if (hrs <= 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('कृपया सही मीटर रीडिंग (घंटे) दर्ज करें!'), backgroundColor: AppColors.danger),
                              );
                              return;
                            }
                            setD(() => saving = true);
                            try {
                              String? uploadedUrl;
                              if (photoBytes != null) {
                                final up = await ApiClient.uploadBytes(
                                  bytes: photoBytes!,
                                  filename: photoName ?? 'meter.jpg',
                                  entityType: 'vehicle',
                                  entityId: vehicle.id,
                                  category: 'meter_photo',
                                  date: _todayISTStr(),
                                );
                                uploadedUrl = (up['data'] as Map?)?['url']?.toString();
                              }
                              await ApiClient.post('/vehicles/${vehicle.id}/driver-meter', body: {
                                'date': _todayISTStr(),
                                'readingType': readingType,
                                'hoursReading': hrs,
                                if (uploadedUrl != null) 'photoUrl': uploadedUrl,
                              });
                              if (mounted) {
                                await context.read<AppDataProvider>().loadForDriver();
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('मीटर रीडिंग $hrs घंटे और फोटो सेव हो गए ✅'),
                                    backgroundColor: AppColors.success,
                                  ),
                                );
                              }
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
                                );
                              }
                            } finally {
                              if (ctx.mounted) setD(() => saving = false);
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openStartWizard() async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    if (data.vehicles.isEmpty) {
      setState(() => _busy = true);
      try {
        await data.loadForDriver();
      } catch (_) {} finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    final driverId = auth.user?.driverId ?? (data.drivers.isNotEmpty ? data.drivers.first.id : 'offline_driver');
    final vehicle = _resolveAssignedVehicle(data, driverId);
    if (vehicle == null) {
      await VoiceService.speak('गाड़ी लोड हो रही है, कृपया एक बार रिफ्रेश करें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('गाड़ी की सूची लोड नहीं हुई — कृपया नीचे खींचकर रिफ्रेश करें'), backgroundColor: AppColors.warning),
        );
      }
      return;
    }
    final started = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => StartWorkWizardScreen(vehicle: vehicle, driverId: driverId)),
    );
    if (started == true && mounted) {
      await data.loadForDriver();
      await _checkOffline();
      await _checkGpsStatus();
      await _syncBackgroundGpsAndBanner();
      _sendLiveGpsPing();
    }
  }

  Future<void> _updateTrips(TimerModel active, int delta) async {
    final next = (active.tripsCount + delta).clamp(1, 999);
    if (next == active.tripsCount) return;
    final data = context.read<AppDataProvider>();
    if (active.id.startsWith('offline_')) {
      final raw = await StorageService.getActiveDriverTimer();
      if (raw != null) {
        raw['tripsCount'] = next;
        await StorageService.saveActiveDriverTimer(raw);
        await data.setActiveTimerLocal(TimerModel.fromJson(raw));
      }
      return;
    }
    try {
      final res = await ApiClient.patch('/timers/${active.id}/trips', body: {'tripsCount': next});
      final updated = res['data'] as Map?;
      if (updated != null) {
        await data.setActiveTimerLocal(TimerModel.fromJson(Map<String, dynamic>.from(updated)));
      }
      await data.loadTimers();
    } catch (_) {}
  }

  Future<void> _pauseLocally(TimerModel active, AppDataProvider data, AuthProvider auth) async {
    final raw = await StorageService.getActiveDriverTimer() ?? active.toJson();
    final nowIso = DateTime.now().toIso8601String();
    final slots = (raw['workSlots'] as List<dynamic>? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (slots.isNotEmpty && slots.last['endTime'] == null) slots.last['endTime'] = nowIso;
    slots.add({'type': 'break', 'startTime': nowIso});
    raw['workSlots'] = slots;
    raw['status'] = 'paused';
    await StorageService.saveActiveDriverTimer(raw);
    await data.setActiveTimerLocal(TimerModel.fromJson(raw));
    await _syncBackgroundGpsAndBanner();
    await VoiceService.speak('ब्रेक शुरू हो गया है। काम का समय रुक गया है।', language: auth.language);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ब्रेक चालू (ऑफलाइन सेव) — काम का समय रुक गया ⏸'), backgroundColor: AppColors.warning),
      );
    }
  }

  Future<void> _resumeLocally(TimerModel active, AppDataProvider data, AuthProvider auth) async {
    final raw = await StorageService.getActiveDriverTimer() ?? active.toJson();
    final nowIso = DateTime.now().toIso8601String();
    final slots = (raw['workSlots'] as List<dynamic>? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (slots.isNotEmpty && slots.last['endTime'] == null) slots.last['endTime'] = nowIso;
    slots.add({'type': 'work', 'startTime': nowIso});
    raw['workSlots'] = slots;
    raw['status'] = 'running';
    await StorageService.saveActiveDriverTimer(raw);
    await data.setActiveTimerLocal(TimerModel.fromJson(raw));
    await _syncBackgroundGpsAndBanner();
    await VoiceService.speak('ब्रेक खत्म — काम फिर से शुरू हो गया है।', language: auth.language);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ब्रेक खत्म (ऑफलाइन सेव) — काम चालू ▶'), backgroundColor: AppColors.success),
      );
    }
  }

  Future<void> _handlePause(TimerModel active) async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    setState(() => _busy = true);
    try {
      if (active.id.startsWith('offline_')) {
        await _pauseLocally(active, data, auth);
        return;
      }
      final res = await ApiClient.post('/timers/${active.id}/pause');
      final updated = res['data'] as Map?;
      if (updated != null) {
        await data.setActiveTimerLocal(TimerModel.fromJson(Map<String, dynamic>.from(updated)));
      }
      try {
        await data.loadTimers();
      } catch (_) {}
      await _syncBackgroundGpsAndBanner();
      await VoiceService.speak('ब्रेक शुरू हो गया है। काम का समय रुक गया है।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ब्रेक चालू — काम का समय रुक गया है ⏸'), backgroundColor: AppColors.warning),
        );
      }
    } catch (e) {
      // Network dropped mid-job in field? Fallback locally so driver is NEVER blocked from taking a break!
      if (e is! ApiException) {
        await _pauseLocally(active, data, auth);
      } else if (mounted) {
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
      if (active.id.startsWith('offline_')) {
        await _resumeLocally(active, data, auth);
        return;
      }
      final res = await ApiClient.post('/timers/${active.id}/resume');
      final updated = res['data'] as Map?;
      if (updated != null) {
        await data.setActiveTimerLocal(TimerModel.fromJson(Map<String, dynamic>.from(updated)));
      }
      try {
        await data.loadTimers();
      } catch (_) {}
      await _syncBackgroundGpsAndBanner();
      await VoiceService.speak('ब्रेक खत्म — काम फिर से शुरू हो गया है।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ब्रेक खत्म — काम फिर से चालू ▶'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      // Network dropped mid-job in field? Resume locally so work continues seamlessly!
      if (e is! ApiException) {
        await _resumeLocally(active, data, auth);
      } else if (mounted) {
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
    final workedBeforeStop = active.workedDurationNow(_now);
    final breakBeforeStop = active.totalBreakDurationNow(_now);

    if (active.billingMode != 'per_trip' && workedBeforeStop.inMinutes < 1) {
      final confirmShort = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('1 मिनट से कम समय!'),
          content: const Text('काम को अभी 1 मिनट भी नहीं हुआ है। क्या वाकई बंद करना है?'),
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
    if (active.id.startsWith('offline_')) {
      try {
        final raw = await StorageService.getActiveDriverTimer() ?? active.toJson();
        final nowIso = DateTime.now().toIso8601String();
        final slots = (raw['workSlots'] as List<dynamic>? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        if (slots.isNotEmpty && slots.last['endTime'] == null) slots.last['endTime'] = nowIso;
        raw['workSlots'] = slots;
        raw['endTime'] = nowIso;
        raw['status'] = 'completed';
        raw['totalWorkMinutes'] = workedBeforeStop.inMinutes;
        raw['totalBreakMinutes'] = breakBeforeStop.inMinutes;
        if (coords != null) {
          raw['endLat'] = coords['lat'];
          raw['endLng'] = coords['lng'];
        }
        await OfflineSyncService.enqueue('timerSessions', raw);
        await LocationService.stopBackgroundTracking();
        await NotificationService.clearDriverWorkBanner();
        await data.setActiveTimerLocal(null);
        await _checkOffline();
        final offlineStopped = TimerModel.fromJson(raw);
        await VoiceService.speak('काम बंद हो गया। अब ऑफलाइन बिल देखें और सेव करें।', language: auth.language);
        if (mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DriverBillSettlementScreen(
                timerId: offlineStopped.id,
                initialTimer: offlineStopped,
              ),
            ),
          );
          await _checkOffline();
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    try {
      final res = await ApiClient.post('/timers/${active.id}/stop', body: {
        'autoCreateRent': true,
        if (coords != null) 'endLat': coords['lat'],
        if (coords != null) 'endLng': coords['lng'],
      });
      final stoppedMap = res['data'] as Map?;
      final stoppedTimer = stoppedMap != null
          ? TimerModel.fromJson(Map<String, dynamic>.from(stoppedMap))
          : active;
      final billPreview = res['billPreview'] is Map
          ? Map<String, dynamic>.from(res['billPreview'] as Map)
          : null;

      await LocationService.stopBackgroundTracking();
      await NotificationService.clearDriverWorkBanner();
      await data.setActiveTimerLocal(null);
      await data.loadForDriver();
      await VoiceService.speak('काम पूरा हो गया। अब ग्राहक का बिल और पेमेंट दर्ज करें।', language: auth.language);
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DriverBillSettlementScreen(
              timerId: active.id,
              initialTimer: stoppedTimer,
              initialBillPreview: billPreview,
            ),
          ),
        );
        if (mounted) await data.loadForDriver();
      }
    } catch (e) {
      // Network dropped mid-job in field? Save stop locally & open offline settlement instead of blocking driver!
      if (e is! ApiException) {
        final raw = await StorageService.getActiveDriverTimer() ?? active.toJson();
        final nowIso = DateTime.now().toIso8601String();
        final slots = (raw['workSlots'] as List<dynamic>? ?? []).map((s) => Map<String, dynamic>.from(s as Map)).toList();
        if (slots.isNotEmpty && slots.last['endTime'] == null) slots.last['endTime'] = nowIso;
        raw['id'] = 'offline_${active.id}';
        raw['clientId'] = active.id;
        raw['workSlots'] = slots;
        raw['endTime'] = nowIso;
        raw['status'] = 'completed';
        raw['totalWorkMinutes'] = workedBeforeStop.inMinutes;
        raw['totalBreakMinutes'] = breakBeforeStop.inMinutes;
        if (coords != null) {
          raw['endLat'] = coords['lat'];
          raw['endLng'] = coords['lng'];
        }
        await OfflineSyncService.enqueue('timerSessions', raw);
        await LocationService.stopBackgroundTracking();
        await NotificationService.clearDriverWorkBanner();
        await data.setActiveTimerLocal(null);
        await _checkOffline();
        final offlineStopped = TimerModel.fromJson(raw);
        if (mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DriverBillSettlementScreen(
                timerId: offlineStopped.id,
                initialTimer: offlineStopped,
              ),
            ),
          );
          await _checkOffline();
        }
      } else if (mounted) {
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
    final activeIdNow = activeTimer?.id;
    if (activeIdNow != _lastSyncedTimerId) {
      _lastSyncedTimerId = activeIdNow;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncBackgroundGpsAndBanner();
        if (activeIdNow != null) _sendLiveGpsPing();
      });
    }
    final isActive = activeTimer != null;
    final isPaused = activeTimer?.isPaused == true;
    final assignedVehicle = _resolveAssignedVehicle(data, user?.driverId);

    final todayIST = _todayISTStr();
    final completedToday = data.timers.where((t) {
      if (t.isActive) return false; // Exclude BOTH running & paused!
      final dt = DateTime.tryParse(t.startTime);
      if (dt == null) return false;
      final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
      final dStr = '${ist.year}-${ist.month.toString().padLeft(2, '0')}-${ist.day.toString().padLeft(2, '0')}';
      final sameDriver = user?.driverId == null || t.driverId == user!.driverId;
      return dStr == todayIST && sameDriver;
    }).toList();

    final totalMinutes = completedToday.fold<int>(
        0, (sum, t) => sum + (t.totalWorkMinutes > 0 ? t.totalWorkMinutes : (t.durationMinutes ?? 0)));
    final todayFormatted = '${totalMinutes ~/ 60}:${(totalMinutes % 60).toString().padLeft(2, '0')}';
    final totalTrips = completedToday
        .where((t) => t.billingMode == 'per_trip')
        .fold<int>(0, (sum, t) => sum + t.tripsCount);

    final nowIst = _now.toUtc().add(const Duration(hours: 5, minutes: 30));
    final currentClockStr = DateFormat('hh:mm a').format(nowIst);

    return RefreshIndicator(
      onRefresh: () async {
        await data.loadForDriver();
        await _checkOffline();
      },
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        children: [
          // 1-Tap Vehicle Switcher Bar (2011 FIRST, then 1410 — always visible when idle!)
          if (!isActive && data.vehicles.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _sortedVehicles(data.vehicles).map((v) {
                  final sel = assignedVehicle?.id == v.id;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: sel,
                      selectedColor: AppColors.darkNavy,
                      backgroundColor: AppColors.card,
                      side: BorderSide(color: sel ? AppColors.darkNavy : AppColors.border),
                      label: Text(
                        '🚜 ${_shortVehicleLabel(v)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: sel ? AppColors.primary : AppColors.darkNavy,
                        ),
                      ),
                      onSelected: (_) => setState(() => _selectedVehicleId = v.id),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Top Identity Card + Live Current Time + Audio Help
          AppCard(
            color: isActive ? (isPaused ? AppColors.warningLight : AppColors.successLight) : AppColors.card,
            borderColor: isActive ? (isPaused ? AppColors.warning : AppColors.success) : AppColors.border,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: isActive ? (isPaused ? AppColors.warning : AppColors.success) : AppColors.darkNavy,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.agriculture, color: Colors.white, size: 30),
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
                      Text(
                        '${assignedVehicle?.registrationNo ?? (user?.name ?? '')} • $currentClockStr',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      _isOnline ? StatusBadge.success(s.online) : StatusBadge.warning(s.offline),
                    ],
                  ),
                ),
                Material(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _speakHelp(activeTimer),
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.volume_up_rounded, color: AppColors.darkNavy, size: 28),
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
                  const Icon(Icons.cloud_upload, color: Color(0xFFB45309), size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$_offlinePending एंट्री भेजना बाकी — यहाँ दबाएं',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // LIVE REAL-TIME WORK & BREAK CLOCK CARD (when Active!)
          if (activeTimer != null) ...[
            Builder(
              builder: (_) {
                final workDur = activeTimer.workedDurationNow(_now);
                final breakDur = activeTimer.currentBreakDurationNow(_now);
                final totalBreakDur = activeTimer.totalBreakDurationNow(_now);
                final custLabel = (activeTimer.customerName?.isNotEmpty == true)
                    ? activeTimer.customerName!
                    : (activeTimer.partyName ?? 'ग्राहक');

                return AppCard(
                  color: AppColors.darkNavy,
                  borderColor: isPaused ? AppColors.warning : AppColors.success,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isPaused ? Icons.pause_circle_filled : Icons.play_circle_filled,
                                color: isPaused ? AppColors.primary : AppColors.success,
                                size: 22,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                isPaused ? 'ब्रेक चालू (काम रुका है)' : 'काम चालू है',
                                style: TextStyle(
                                  color: isPaused ? AppColors.primary : AppColors.success,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'शुरू: ${_formatIstTime(activeTimer.startTime)}',
                            style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'ग्राहक: $custLabel',
                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      // BIG WALL-CLOCK START TIME (exact diary print time — NO scary ticking seconds!)
                      const Text('डायरी में दर्ज चालू समय', style: TextStyle(color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      FittedBox(
                        child: Text(
                          _formatIstTime(activeTimer.startTime),
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                      Text(
                        'अभी का समय: $currentClockStr',
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      // Small calm minute-only duration badge at bottom (zero seconds!)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white12,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          isPaused
                              ? '⏸ ब्रेक चालू (${_formatMinutesOnly(breakDur)}) • काम: ${_formatMinutesOnly(workDur)}'
                              : '⏱ कुल चला: ${_formatMinutesOnly(workDur)}${totalBreakDur.inMinutes > 0 ? ' • ब्रेक: ${totalBreakDur.inMinutes} मि' : ''}',
                          style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (activeTimer.billingMode == 'per_trip') ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.primary),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                style: IconButton.styleFrom(backgroundColor: Colors.white24),
                                icon: const Icon(Icons.remove, color: Colors.white),
                                onPressed: () => _updateTrips(activeTimer, -1),
                              ),
                              Column(
                                children: [
                                  const Text('कुल फेरे / ट्रिप', style: TextStyle(color: Colors.white70, fontSize: 11)),
                                  Text(
                                    '${activeTimer.tripsCount}',
                                    style: const TextStyle(color: AppColors.primary, fontSize: 28, fontWeight: FontWeight.w900),
                                  ),
                                ],
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: AppColors.darkNavy,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                ),
                                icon: const Icon(Icons.add, size: 20),
                                label: const Text('+1 फेरा', style: TextStyle(fontWeight: FontWeight.w900)),
                                onPressed: () => _updateTrips(activeTimer, 1),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (activeTimer.workSlots.isNotEmpty) ...[
                        const Divider(color: Colors.white24, height: 18),
                        ...activeTimer.workSlots.map((sl) {
                          final isBrk = sl['type'] == 'break';
                          final sTxt = _formatIstTime(sl['startTime']?.toString());
                          final eRaw = sl['endTime']?.toString();
                          final eTxt = (eRaw != null && eRaw.isNotEmpty) ? _formatIstTime(eRaw) : 'चालू';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isBrk ? '⏸ ब्रेक' : '▶ काम',
                                  style: TextStyle(
                                    color: isBrk ? AppColors.primary : AppColors.success,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '$sTxt  →  $eTxt',
                                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 12),

            // COMPACT SIDE-BY-SIDE BREAK & STOP BUTTONS (keeps big clock prominent above!)
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 64,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isPaused ? AppColors.success : AppColors.warning,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: Icon(isPaused ? Icons.play_circle_filled : Icons.pause_circle_filled, size: 26),
                      label: Text(
                        isPaused ? 'फिर शुरू' : 'ब्रेक लें',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (isPaused) {
                                _handleResume(activeTimer);
                              } else {
                                final ok = await _confirmPocketAction(
                                  title: 'ब्रेक लेना है?',
                                  voicePrompt: 'क्या आप ब्रेक लेना चाहते हैं?',
                                  confirmText: 'हाँ, ब्रेक',
                                  confirmColor: AppColors.warning,
                                );
                                if (ok) _handlePause(activeTimer);
                              }
                            },
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 64,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.stop_rounded, size: 28),
                      label: const Text(
                        'काम बंद & बिल',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              final ok = await _confirmPocketAction(
                                title: 'काम बंद करके बिल बनाएं?',
                                voicePrompt: 'क्या आप काम बंद करके बिल बनाना चाहते हैं?',
                                confirmText: 'हाँ, बंद करें',
                                confirmColor: AppColors.danger,
                              );
                              if (ok) _handleStop(activeTimer);
                            },
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            // BIG LIVE MOBILE CLOCK BEFORE START (so driver shows customer exact time before pressing START!)
            AppCard(
              color: AppColors.darkNavy,
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
              child: Column(
                children: [
                  const Text('अभी का असली समय (मोबाइल घड़ी)',
                      style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  FittedBox(
                    child: Text(
                      currentClockStr,
                      style: const TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                  Text(
                    DateFormat('dd MMMM yyyy').format(nowIst),
                    style: const TextStyle(color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ZERO CLUTTER: ONE GIANT GREEN START BUTTON -> 3-STEP WIZARD!
            _MegaDriverButton(
              label: 'नया काम शुरू करें',
              subLabel: '▶ START WORK (आसान 3 स्टेप)',
              icon: Icons.play_arrow_rounded,
              color: AppColors.success,
              enabled: true,
              loading: _busy,
              onPressed: _openStartWizard,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
                side: const BorderSide(color: AppColors.darkNavy, width: 1.4),
                backgroundColor: AppColors.primaryLight,
              ),
              icon: const Icon(Icons.speed, color: AppColors.darkNavy, size: 22),
              label: const Text(
                '📸 आज का मीटर फोटो (सुबह / शाम)',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppColors.darkNavy),
              ),
              onPressed: _busy ? null : () => _openDailyMeterPhotoSheet(assignedVehicle),
            ),
          ],

          const SizedBox(height: 18),

          // Today's Simple Summary Cards
          Row(
            children: [
              Expanded(
                child: AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                  child: Column(
                    children: [
                      const Icon(Icons.timer_rounded, color: AppColors.primaryDark, size: 32),
                      const SizedBox(height: 4),
                      FittedBox(
                        child: Text(
                          todayFormatted,
                          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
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
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                  child: Column(
                    children: [
                      const Icon(Icons.local_shipping_rounded, color: AppColors.warning, size: 32),
                      const SizedBox(height: 4),
                      FittedBox(
                        child: Text(
                          '$totalTrips',
                          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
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

          if (completedToday.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.history, color: AppColors.darkNavy),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('आखिरी पूरा काम', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                        Text(
                          '${_formatIstTime(completedToday.first.startTime)} → ${_formatIstTime(completedToday.first.endTime)} (${completedToday.first.formattedDuration})',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 54),
              side: const BorderSide(color: AppColors.darkNavy),
            ),
            icon: const Icon(Icons.call, color: AppColors.success),
            label: const Text('मालिक को फोन करें', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            onPressed: () async {
              String phone = '9214555155';
              try {
                final cached = await StorageService.getBusinessCache();
                if (cached['ownerPhone']?.trim().isNotEmpty == true) {
                  phone = cached['ownerPhone']!.trim();
                }
                final res = await ApiClient.get('/settings');
                final dataMap = (res['data'] as Map?) ?? {};
                final livePhone = (dataMap['owner_phone'] ?? dataMap['business_phone'] ?? '').toString().trim();
                if (livePhone.isNotEmpty) {
                  phone = livePhone;
                  await StorageService.saveBusinessCache({...cached, 'ownerPhone': livePhone});
                }
              } catch (_) {}
              await launchUrl(Uri.parse('tel:$phone'));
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
      height: 104,
      width: double.infinity,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: enabled ? color : color.withValues(alpha: 0.35),
          foregroundColor: Colors.white,
          elevation: enabled ? 4 : 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        onPressed: enabled && !loading ? onPressed : null,
        child: loading
            ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 3)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 46),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          subLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w700),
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
