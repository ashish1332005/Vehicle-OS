import 'dart:async';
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

/// Live Fleet Map (OpenStreetMap) with:
/// - 20s live auto-refresh of every driver's GPS pin
/// - Full route Polyline trail showing everywhere the driver went
/// - Automatic Stop markers (where driver stayed >= 3 minutes)
/// - Distance (km), Call Driver, and Google Maps link
class FleetMapScreen extends StatefulWidget {
  const FleetMapScreen({super.key});

  @override
  State<FleetMapScreen> createState() => _FleetMapScreenState();
}

class _FleetMapScreenState extends State<FleetMapScreen> {
  final MapController _mapCtrl = MapController();
  Timer? _autoRefresh;
  List<Map<String, dynamic>> _pins = [];
  Map<String, dynamic>? _activeRoute;
  bool _loading = true;
  bool _loadingRoute = false;

  @override
  void initState() {
    super.initState();
    _load();
    _autoRefresh = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _activeRoute == null) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/timers/map-locations');
      _pins = (res['data'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((e) => e['lat'] != null && e['lng'] != null)
          .toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openRoute(Map<String, dynamic> p) async {
    final timerId = p['timerId']?.toString();
    if (timerId == null || timerId.isEmpty) return;
    setState(() => _loadingRoute = true);
    try {
      final res = await ApiClient.get('/timers/$timerId/route');
      final route = Map<String, dynamic>.from(res['data'] as Map);
      setState(() => _activeRoute = route);
      final pts = (route['points'] as List<dynamic>? ?? []);
      if (pts.isNotEmpty) {
        final first = Map<String, dynamic>.from(pts.last as Map);
        _mapCtrl.move(LatLng((first['lat'] as num).toDouble(), (first['lng'] as num).toDouble()), 14);
      }
      if (mounted) _showRouteSheet(route);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingRoute = false);
    }
  }

  void _showRouteSheet(Map<String, dynamic> r) {
    final mobile = r['driverMobile']?.toString();
    final isRunning = r['status'] == 'running';
    final stops = (r['stops'] as List<dynamic>? ?? []);
    final pts = (r['points'] as List<dynamic>? ?? []);
    final lastPt = pts.isNotEmpty ? Map<String, dynamic>.from(pts.last as Map) : null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${r['vehicleName']} (${r['registrationNo'] ?? ''})',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  isRunning ? StatusBadge.success('LIVE') : StatusBadge.info('DONE'),
                ],
              ),
              const Divider(height: 18),
              Text('ड्राइवर: ${r['driverName'] ?? '-'}  •  पार्टी: ${r['partyName'] ?? '-'}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('दूरी: ${r['distanceKm'] ?? 0} km',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                  Text('GPS Points: ${r['pointsCount'] ?? 0}'),
                  Text('रुके: ${stops.length} बार',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.danger)),
                ],
              ),
              if (stops.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('कहाँ-कहाँ रुके (Stops >= 3 min):',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 6),
                ...stops.map((raw) {
                  final s = Map<String, dynamic>.from(raw as Map);
                  final from = s['from']?.toString() ?? '';
                  final timeStr = from.length >= 16 ? from.substring(11, 16) : '';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      onTap: () => launchUrl(
                        Uri.parse('https://www.google.com/maps?q=${s['lat']},${s['lng']}'),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.pause_circle_filled, color: AppColors.warning, size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text('$timeStr बजे — ${s['minutes']} मिनट रुके')),
                          const Text('Map →', style: TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  );
                }),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  if (mobile != null && mobile.isNotEmpty) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.call, color: AppColors.success),
                        label: const Text('कॉल'),
                        onPressed: () => launchUrl(Uri.parse('tel:$mobile')),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (lastPt != null)
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.navigation),
                        label: const Text('Google Maps'),
                        onPressed: () => launchUrl(
                          Uri.parse('https://www.google.com/maps?q=${lastPt['lat']},${lastPt['lng']}'),
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(message: 'मैप लोड हो रहा है...');

    if (_pins.isEmpty) {
      return EmptyState(
        icon: Icons.map_outlined,
        message: 'अभी कोई GPS लोकेशन नहीं मिली।\nड्राइवर जब START / STOP दबाएगा तब वाहन व पूरा रूट यहाँ दिखेगा।',
        actionLabel: 'रिफ्रेश',
        onAction: _load,
      );
    }

    final firstLat = (_pins.first['lat'] as num).toDouble();
    final firstLng = (_pins.first['lng'] as num).toDouble();

    final routePoints = (_activeRoute?['points'] as List<dynamic>? ?? [])
        .map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          return LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble());
        })
        .toList();

    final routeStops = (_activeRoute?['stops'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return Column(
      children: [
        if (_activeRoute != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: AppColors.primaryLight,
            child: Row(
              children: [
                const Icon(Icons.route, color: AppColors.darkNavy, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'रूट: ${_activeRoute!['vehicleName']} (${_activeRoute!['distanceKm']} km, ${routeStops.length} stops)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _activeRoute = null),
                  child: const Text('सभी वाहन'),
                ),
              ],
            ),
          ),
        if (_loadingRoute) const LinearProgressIndicator(),
        Expanded(
          flex: 3,
          child: FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: LatLng(firstLat, firstLng),
              initialZoom: 12,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.vehicleos.app',
              ),
              if (routePoints.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      strokeWidth: 5,
                      color: AppColors.darkNavy,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_activeRoute == null)
                    ..._pins.map((p) {
                      final lat = (p['lat'] as num).toDouble();
                      final lng = (p['lng'] as num).toDouble();
                      final isRunning = p['status'] == 'running';
                      return Marker(
                        point: LatLng(lat, lng),
                        width: 48,
                        height: 48,
                        child: GestureDetector(
                          onTap: () => _openRoute(p),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isRunning ? AppColors.success : AppColors.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                            ),
                            child: Icon(
                              Icons.agriculture,
                              color: isRunning ? Colors.white : AppColors.darkNavy,
                              size: 22,
                            ),
                          ),
                        ),
                      );
                    }),
                  if (routePoints.isNotEmpty)
                    Marker(
                      point: routePoints.first,
                      width: 36,
                      height: 36,
                      child: const Icon(Icons.play_circle_fill, color: AppColors.success, size: 32),
                    ),
                  if (routePoints.length >= 2)
                    Marker(
                      point: routePoints.last,
                      width: 36,
                      height: 36,
                      child: const Icon(Icons.location_on, color: AppColors.danger, size: 34),
                    ),
                  ...routeStops.map((s) => Marker(
                        point: LatLng((s['lat'] as num).toDouble(), (s['lng'] as num).toDouble()),
                        width: 32,
                        height: 32,
                        child: const Icon(Icons.pause_circle_filled, color: AppColors.warning, size: 28),
                      )),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _pins.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final p = _pins[i];
                final isRunning = p['status'] == 'running';
                return AppCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () => _openRoute(p),
                  child: Row(
                    children: [
                      Icon(Icons.route, color: isRunning ? AppColors.success : AppColors.darkNavy, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${p['vehicleName']} (${p['registrationNo'] ?? ''})',
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(
                              '${p['driverName'] ?? '-'} • ${p['pointsCount'] ?? 0} GPS points',
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      isRunning ? StatusBadge.success('LIVE') : StatusBadge.info('रूट देखें'),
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
