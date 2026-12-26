import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_action_button.dart';
import '../../../core/widgets/status_badge.dart';

class LiveTimerScreen extends StatefulWidget {
  const LiveTimerScreen({super.key});

  @override
  State<LiveTimerScreen> createState() => _LiveTimerScreenState();
}

class _LiveTimerScreenState extends State<LiveTimerScreen> {
  String? _vehicleId;
  String? _driverId;
  String? _partyId;
  bool _busy = false;

  String _formatIstDateTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('dd MMM, hh:mm a').format(ist);
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  Future<void> _startTimer() async {
    if (_vehicleId == null || _driverId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('कृपया वाहन और ड्राइवर चुनें')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/start', body: {
        'vehicleId': _vehicleId,
        'driverId': _driverId,
        'partyId': _partyId,
        'billingMode': 'per_hour',
      });
      final data = context.read<AppDataProvider>();
      await Future.wait([data.loadTimers(), data.loadDashboard()]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('टाइमर शुरू हो गया!'), backgroundColor: AppColors.success),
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

  Future<void> _stopTimer(String timerId) async {
    setState(() => _busy = true);
    try {
      await ApiClient.post('/timers/$timerId/stop', body: {'autoCreateRent': true});
      final data = context.read<AppDataProvider>();
      await Future.wait([data.loadTimers(), data.loadRent(), data.loadDashboard()]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('टाइमर बंद हुआ और किराया रिकॉर्ड सेव हो गया!'), backgroundColor: AppColors.success),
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
    final data = context.watch<AppDataProvider>();
    final running = data.runningTimers;

    return RefreshIndicator(
      onRefresh: () => data.loadTimers(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('नया मशीन टाइमर शुरू करें', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _vehicleId,
                  decoration: const InputDecoration(labelText: 'वाहन चुनें'),
                  items: data.vehicles
                      .map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.registrationNo})')))
                      .toList(),
                  onChanged: (v) => setState(() => _vehicleId = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _driverId,
                  decoration: const InputDecoration(labelText: 'ड्राइवर चुनें'),
                  items: data.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))).toList(),
                  onChanged: (v) => setState(() => _driverId = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  value: _partyId,
                  decoration: const InputDecoration(labelText: 'पार्टी चुनें'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('-- बाद में चुनें --')),
                    ...data.parties.map((p) => DropdownMenuItem(value: p.id, child: Text(p.displayLabel, overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setState(() => _partyId = v),
                ),
                const SizedBox(height: 14),
                BigActionButton(
                  label: 'START',
                  icon: Icons.play_arrow_rounded,
                  color: AppColors.success,
                  loading: _busy,
                  height: 62,
                  onPressed: _startTimer,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('चल रहे टाइमर (${running.length})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (running.isEmpty)
            const AppCard(child: Text('अभी कोई मशीन चालू नहीं है।'))
          else
            ...running.map(
              (t) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  borderColor: AppColors.success,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(t.vehicleName,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          ),
                          t.isPaused
                              ? StatusBadge.warning('ब्रेक (PAUSED)')
                              : StatusBadge.success('चालू (RUNNING)'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('ड्राइवर: ${t.driverName} • ग्राहक: ${t.customerName ?? t.partyName ?? "-"}'),
                      Text('शुरू समय: ${_formatIstDateTime(t.startTime)}',
                          style: const TextStyle(color: AppColors.darkNavy, fontWeight: FontWeight.w700, fontSize: 13)),
                      if (t.startLat != null && t.startLng != null) ...[
                        const SizedBox(height: 6),
                        TextButton.icon(
                          icon: const Icon(Icons.location_on, color: AppColors.primary, size: 18),
                          label: const Text('GPS लोकेशन (Google Maps में देखें)'),
                          onPressed: () async {
                            final uri = Uri.parse('https://www.google.com/maps?q=${t.startLat},${t.startLng}');
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      BigActionButton(
                        label: 'STOP',
                        icon: Icons.stop_rounded,
                        color: AppColors.danger,
                        loading: _busy,
                        height: 56,
                        onPressed: () => _stopTimer(t.id),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 20),
          const Text('टाइमर इतिहास (History)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          ...data.timers.where((t) => !t.isActive).take(15).map(
            (t) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${t.vehicleName} • ${t.driverName}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                            '${_formatIstTime(t.startTime)} → ${_formatIstTime(t.endTime)} • ${t.formattedDuration}',
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    StatusBadge.info(t.status.toUpperCase()),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
