import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/big_action_button.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/timer_model.dart';

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  bool _busy = false;
  bool _isOnline = true;
  int _offlinePending = 0;

  @override
  void initState() {
    super.initState();
    _checkOffline();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _updateElapsed());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _checkOffline() async {
    final cnt = await OfflineSyncService.pendingCount();
    if (mounted) setState(() => _offlinePending = cnt);
  }

  TimerModel? _myActiveTimer(AppDataProvider data, String? driverId) {
    final running = data.runningTimers;
    if (running.isEmpty) return null;
    if (driverId != null) {
      return running.where((t) => t.driverId == driverId).firstOrNull;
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

  Future<void> _handleStart() async {
    final auth = context.read<AuthProvider>();
    final data = context.read<AppDataProvider>();
    final s = auth.strings;
    final driverId = auth.user?.driverId ?? (data.drivers.isNotEmpty ? data.drivers.first.id : null);
    final vehicle = data.vehicles.isNotEmpty ? data.vehicles.first : null;
    if (vehicle == null || driverId == null) {
      await VoiceService.speak('वाहन नहीं मिला। कृपया मालिक से संपर्क करें।', language: auth.language);
      return;
    }

    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/start', body: {
        'vehicleId': vehicle.id,
        'driverId': driverId,
        'billingMode': 'per_hour',
      });
      setState(() => _isOnline = true);
      await data.loadTimers();
      await VoiceService.speak(s.workStartedAudio, language: auth.language);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.workStartedAudio, style: const TextStyle(fontSize: 16)),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (_) {
      // Save offline if no network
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
            content: Text('इंटरनेट नहीं है — काम ऑफलाइन सेव हो गया!'),
            backgroundColor: AppColors.warning,
          ),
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

    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/${active.id}/stop', body: {'autoCreateRent': true});
      await data.loadTimers();
      await VoiceService.speak(s.workCompletedAudio, language: auth.language);
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle, color: AppColors.success, size: 72),
                const SizedBox(height: 12),
                Text(s.workCompletedTitle,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('कुल समय: ${_formatDuration(_elapsed)}',
                    style: const TextStyle(fontSize: 16, color: AppColors.textSecondary)),
              ],
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ठीक है (OK)'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      await VoiceService.speak('काम बंद करने में समस्या आई। दोबारा कोशिश करें।', language: auth.language);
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
    final assignedVehicle = data.vehicles.isNotEmpty ? data.vehicles.first : null;
    final completedToday = data.timers.where((t) => !t.isRunning).toList();
    final totalHours = completedToday.fold<double>(0, (sum, t) => sum + (t.durationHours ?? 0));
    final totalTrips = completedToday.fold<int>(0, (sum, t) => sum + t.tripsCount);

    return RefreshIndicator(
      onRefresh: () async {
        await data.loadAll();
        await _checkOffline();
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Driver Identity + Online/Offline Status
          AppCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppColors.primaryLight,
                  child: const Icon(Icons.person, color: AppColors.primary, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user?.name ?? 'Driver',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text(
                        assignedVehicle != null
                            ? '${assignedVehicle.name} • ${assignedVehicle.registrationNo}'
                            : 'वाहन तैयार है',
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                _isOnline ? StatusBadge.success(s.online) : StatusBadge.warning(s.offline),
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
                  const Icon(Icons.cloud_upload, color: Color(0xFFB45309)),
                  const SizedBox(width: 10),
                  Expanded(child: Text('$_offlinePending ऑफलाइन एंट्री सिंक बाकी है — टैप करें')),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Live Running Time Banner
          if (activeTimer != null)
            AppCard(
              color: AppColors.successLight,
              borderColor: AppColors.success,
              child: Column(
                children: [
                  Text(s.runningTime,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.success)),
                  const SizedBox(height: 4),
                  Text(
                    _formatDuration(_elapsed),
                    style: const TextStyle(
                      fontSize: 42,
                      fontWeight: FontWeight.w800,
                      color: AppColors.darkNavy,
                      letterSpacing: 2,
                    ),
                  ),
                  Text(activeTimer.vehicleName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ],
              ),
            ),

          const SizedBox(height: 18),

          // LARGE GREEN START WORK BUTTON
          BigActionButton(
            label: s.startWork,
            icon: Icons.play_arrow_rounded,
            color: AppColors.success,
            loading: _busy && activeTimer == null,
            height: 84,
            onPressed: activeTimer == null ? _handleStart : null,
          ),
          const SizedBox(height: 14),

          // LARGE RED STOP WORK BUTTON
          BigActionButton(
            label: s.stopWork,
            icon: Icons.stop_rounded,
            color: AppColors.danger,
            loading: _busy && activeTimer != null,
            height: 84,
            onPressed: activeTimer != null ? () => _handleStop(activeTimer) : null,
          ),

          const SizedBox(height: 22),

          // Today's Hours & Trips Simple Cards
          Row(
            children: [
              Expanded(
                child: AppCard(
                  child: Column(
                    children: [
                      const Icon(Icons.timer, color: AppColors.primary, size: 32),
                      const SizedBox(height: 6),
                      Text(totalHours.toStringAsFixed(1),
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                      Text(s.todayHours, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppCard(
                  child: Column(
                    children: [
                      const Icon(Icons.local_shipping, color: AppColors.warning, size: 32),
                      const SizedBox(height: 6),
                      Text('$totalTrips',
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                      Text(s.todayTrips, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          if (completedToday.isNotEmpty) ...[
            Text(s.lastWork, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            AppCard(
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: AppColors.success, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(completedToday.first.vehicleName,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        Text('${completedToday.first.durationHours ?? 0} घंटे • ${completedToday.first.tripsCount} फेरे',
                            style: const TextStyle(color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
