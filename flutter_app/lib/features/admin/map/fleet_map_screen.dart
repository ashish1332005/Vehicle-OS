import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/status_badge.dart';

/// Live Fleet Map using OpenStreetMap (no paid Google Maps API key required).
/// Displays GPS pins captured whenever drivers press START / STOP.
class FleetMapScreen extends StatefulWidget {
  const FleetMapScreen({super.key});

  @override
  State<FleetMapScreen> createState() => _FleetMapScreenState();
}

class _FleetMapScreenState extends State<FleetMapScreen> {
  List<Map<String, dynamic>> _pins = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/timers/map-locations');
      _pins = (res['data'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((e) => e['lat'] != null && e['lng'] != null)
          .toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(message: 'मैप लोड हो रहा है...');

    if (_pins.isEmpty) {
      return EmptyState(
        icon: Icons.map_outlined,
        message: 'अभी कोई GPS लोकेशन नहीं मिली।\nड्राइवर जब START / STOP दबाएगा तब वाहन यहाँ मैप पर दिखेंगे।',
        actionLabel: 'रिफ्रेश',
        onAction: _load,
      );
    }

    final firstLat = (_pins.first['lat'] as num).toDouble();
    final firstLng = (_pins.first['lng'] as num).toDouble();

    return Column(
      children: [
        Expanded(
          flex: 3,
          child: FlutterMap(
            options: MapOptions(
              initialCenter: LatLng(firstLat, firstLng),
              initialZoom: 11,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.vehicleos.app',
              ),
              MarkerLayer(
                markers: _pins.map((p) {
                  final lat = (p['lat'] as num).toDouble();
                  final lng = (p['lng'] as num).toDouble();
                  final isRunning = p['status'] == 'running';
                  return Marker(
                    point: LatLng(lat, lng),
                    width: 48,
                    height: 48,
                    child: GestureDetector(
                      onTap: () {
                        final uri = Uri.parse('https://www.google.com/maps?q=$lat,$lng');
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: isRunning ? AppColors.success : AppColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: const Icon(Icons.agriculture, color: Colors.white, size: 22),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: _pins.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final p = _pins[i];
                final isRunning = p['status'] == 'running';
                final lat = (p['lat'] as num).toDouble();
                final lng = (p['lng'] as num).toDouble();
                return AppCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () => launchUrl(
                    Uri.parse('https://www.google.com/maps?q=$lat,$lng'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.location_on,
                          color: isRunning ? AppColors.success : AppColors.primary, size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${p['vehicleName']} (${p['registrationNo'] ?? ''})',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('ड्राइवर: ${p['driverName'] ?? '-'} • पार्टी: ${p['partyName'] ?? '-'}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      isRunning ? StatusBadge.success('RUNNING') : StatusBadge.info('LAST LOC'),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
