import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/location_service.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/timer_model.dart';
import '../../models/vehicle_model.dart';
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

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  Timer? _ticker;
  Timer? _gpsPingTicker;
  DateTime _now = DateTime.now();
  bool _busy = false;
  bool _isOnline = true;
  int _offlinePending = 0;

  @override
  void initState() {
    super.initState();
    _checkOffline();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _gpsPingTicker = Timer.periodic(const Duration(seconds: 30), (_) => _sendLiveGpsPing());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _gpsPingTicker?.cancel();
    super.dispose();
  }

  Future<void> _sendLiveGpsPing() async {
    if (!mounted) return;
    final data = context.read<AppDataProvider>();
    final driverId = context.read<AuthProvider>().user?.driverId;
    final active = _myActiveTimer(data, driverId);
    if (active == null || !active.isRunning) return;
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

  VehicleModel? _resolveAssignedVehicle(AppDataProvider data, String? driverId) {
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

  Future<void> _speakHelp(TimerModel? active) async {
    final lang = context.read<AuthProvider>().language;
    final msg = active == null
        ? 'मशीन बंद है। नया काम शुरू करने के लिए बड़ा हरा बटन दबाएं।'
        : active.isPaused
            ? 'अभी ब्रेक चालू है। काम फिर से शुरू करने के लिए हरा बटन दबाएं।'
            : 'मशीन चालू है। खाने के ब्रेक के लिए पीला बटन और काम खत्म होने पर लाल बटन दबाएं।';
    await VoiceService.speak(msg, language: lang);
  }

  Future<void> _openStartWizard() async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    final driverId = auth.user?.driverId ?? (data.drivers.isNotEmpty ? data.drivers.first.id : null);
    final vehicle = _resolveAssignedVehicle(data, driverId);
    if (vehicle == null || driverId == null) {
      await VoiceService.speak('वाहन नहीं मिला। मालिक को फोन करें।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('वाहन नहीं मिला — मालिक को कॉल करें'), backgroundColor: AppColors.danger),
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
    }
  }

  Future<void> _handlePause(TimerModel active) async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/${active.id}/pause');
      await data.loadTimers();
      await VoiceService.speak('ब्रेक शुरू हो गया है। काम का समय रुक गया है।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ब्रेक चालू — काम का समय रुक गया है ⏸'), backgroundColor: AppColors.warning),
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
      await VoiceService.speak('ब्रेक खत्म — काम फिर से शुरू हो गया है।', language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ब्रेक खत्म — काम फिर से चालू ▶'), backgroundColor: AppColors.success),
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
    final stopTimeIso = DateTime.now().toIso8601String();
    try {
      await ApiClient.post('/timers/${active.id}/stop', body: {
        'autoCreateRent': true,
        if (coords != null) 'endLat': coords['lat'],
        if (coords != null) 'endLng': coords['lng'],
      });
      await data.loadForDriver();
      await VoiceService.speak(s.workCompletedAudio, language: auth.language);
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle, color: AppColors.success, size: 78),
                const SizedBox(height: 10),
                Text(
                  s.workCompletedTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                Text(
                  'शुरू: ${_formatIstTime(active.startTime)}  →  बंद: ${_formatIstTime(stopTimeIso)}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Text(
                  'कुल काम: ${_formatDuration(workedBeforeStop)}',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                ),
                if (breakBeforeStop.inMinutes > 0)
                  Text(
                    'ब्रेक समय: ${breakBeforeStop.inMinutes} मिनट (बिल में नहीं)',
                    style: const TextStyle(fontSize: 13, color: AppColors.warning, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 52),
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ठीक है', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
            ],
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
    final totalTrips = completedToday.fold<int>(0, (sum, t) => sum + t.tripsCount);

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
                      const SizedBox(height: 6),
                      const Text('असली काम का समय', style: TextStyle(color: Colors.white54, fontSize: 12)),
                      FittedBox(
                        child: Text(
                          _formatDuration(workDur),
                          style: TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.w900,
                            color: isPaused ? Colors.white60 : Colors.white,
                            letterSpacing: 2.5,
                          ),
                        ),
                      ),
                      if (isPaused) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'ब्रेक समय: ${_formatDuration(breakDur)}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: AppColors.darkNavy,
                            ),
                          ),
                        ),
                      ] else if (totalBreakDur.inMinutes > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          'कुल ब्रेक लिया: ${totalBreakDur.inMinutes} मिनट',
                          style: const TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w700),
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
            const SizedBox(height: 14),

            // PAUSE / RESUME BUTTON
            _MegaDriverButton(
              label: isPaused ? 'ब्रेक खत्म / फिर शुरू' : 'ब्रेक लें (खाना / चाय)',
              subLabel: isPaused ? '▶ RESUME WORK' : '⏸ PAUSE BREAK',
              icon: isPaused ? Icons.play_circle_filled : Icons.pause_circle_filled,
              color: isPaused ? AppColors.success : AppColors.warning,
              enabled: true,
              loading: _busy,
              onPressed: () => isPaused ? _handleResume(activeTimer) : _handlePause(activeTimer),
            ),
            const SizedBox(height: 12),

            // STOP BUTTON
            _MegaDriverButton(
              label: s.stopWork,
              subLabel: '■ STOP WORK',
              icon: Icons.stop_rounded,
              color: AppColors.danger,
              enabled: true,
              loading: _busy,
              onPressed: () => _handleStop(activeTimer),
            ),
          ] else ...[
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
            onPressed: () => launchUrl(Uri.parse('tel:9521066616')),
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
