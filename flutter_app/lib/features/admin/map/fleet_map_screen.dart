import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/status_badge.dart';

/// Clean, Zero-Confusion Live Fleet Map (OpenStreetMap):
/// - Top 1-tap Filter Strip: सभी | 🟢 चालू | 🟡 ब्रेक | 🔄 रिफ्रेश
/// - Vehicle Number Labels (1410, 2011) directly on every map marker!
/// - Tap any vehicle -> Map stays FULL & visible with route line + stops; compact bar at bottom
///   shows distance, driver, Call, Google Maps, and on-demand Stop List!
/// - 15s live auto-refresh for both pins AND active running/paused route polyline + IST timestamps.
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
  String _filter = 'all'; // all | running | paused
  bool _loading = true;
  bool _loadingRoute = false;

  @override
  void initState() {
    super.initState();
    _load(autoSelectRunning: true);
    _autoRefresh = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted) return;
      _load(silent: true);
      final st = _activeRoute?['status']?.toString();
      if (_activeRoute != null && (st == 'running' || st == 'paused')) {
        _refreshActiveRoute(followCamera: true);
      }
    });
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    _mapCtrl.dispose();
    super.dispose();
  }

  String _shortVehLabel(Map<String, dynamic> p) {
    final reg = p['registrationNo']?.toString().trim() ?? '';
    final m = RegExp(r'(\d{4})\s*$').firstMatch(reg);
    if (m != null) return m.group(1)!;
    final name = p['vehicleName']?.toString().trim() ?? 'JCB';
    return name.length > 8 ? name.substring(0, 8) : name;
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  String _formatLastSeen(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inSeconds < 10) return 'अभी';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s पहले';
    if (diff.inMinutes < 60) return '${diff.inMinutes} मि पहले';
    return _formatIstTime(iso);
  }

  Future<void> _load({bool silent = false, bool autoSelectRunning = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/timers/map-locations');
      _pins = (res['data'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((e) => e['lat'] != null && e['lng'] != null)
          .toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
    if (autoSelectRunning && mounted && _activeRoute == null && _pins.isNotEmpty) {
      final running = _pins.where((p) => p['status'] == 'running' || p['status'] == 'paused');
      if (running.isNotEmpty) {
        await _openRoute(running.first);
      }
    }
  }

  Future<void> _refreshActiveRoute({bool followCamera = false}) async {
    final timerId = _activeRoute?['timerId']?.toString();
    if (timerId == null || timerId.isEmpty) return;
    try {
      final res = await ApiClient.get('/timers/$timerId/route');
      final route = Map<String, dynamic>.from(res['data'] as Map);
      if (mounted && _activeRoute?['timerId']?.toString() == timerId) {
        setState(() => _activeRoute = route);
        if (followCamera) {
          final pts = (route['points'] as List<dynamic>? ?? []);
          if (pts.isNotEmpty) {
            final last = Map<String, dynamic>.from(pts.last as Map);
            final lat = (last['lat'] as num?)?.toDouble();
            final lng = (last['lng'] as num?)?.toDouble();
            if (lat != null && lng != null) {
              try {
                _mapCtrl.move(LatLng(lat, lng), _mapCtrl.camera.zoom);
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {}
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
        final last = Map<String, dynamic>.from(pts.last as Map);
        final lat = (last['lat'] as num?)?.toDouble();
        final lng = (last['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            try {
              _mapCtrl.move(LatLng(lat, lng), 14);
            } catch (_) {}
          });
        }
      }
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

  void _showStopsSheet(Map<String, dynamic> r) {
    final stops = (r['stops'] as List<dynamic>? ?? []);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${r['vehicleName']} — कहाँ-कहाँ रुके (${stops.length})',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                'ड्राइवर: ${r['driverName'] ?? '-'} • दूरी: ${r['distanceKm'] ?? 0} km • GPS Points: ${r['pointsCount'] ?? 0}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
              const Divider(height: 18),
              if (stops.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('3 मिनट या उससे ज़्यादा का कोई स्टॉप नहीं मिला।'),
                )
              else
                ...stops.map((raw) {
                  final s = Map<String, dynamic>.from(raw as Map);
                  final fromIst = _formatIstTime(s['from']?.toString());
                  final toIst = _formatIstTime(s['to']?.toString());
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => launchUrl(
                        Uri.parse('https://www.google.com/maps?q=${s['lat']},${s['lng']}'),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.pause_circle_filled, color: AppColors.warning, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$fromIst – $toIst • ${s['minutes']} मिनट रुके',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const Text('Google Maps →',
                              style: TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.w800, fontSize: 12)),
                        ],
                      ),
                    ),
                  );
                }),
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
        message: 'अभी कोई GPS लोकेशन नहीं मिली।\nड्राइवर जब START दबाएगा तब वाहन व पूरा रूट यहाँ दिखेगा।',
        actionLabel: 'रिफ्रेश',
        onAction: _load,
      );
    }

    final runningCount = _pins.where((p) => p['status'] == 'running').length;
    final pausedCount = _pins.where((p) => p['status'] == 'paused').length;
    final filteredPins = _filter == 'all'
        ? _pins
        : _pins.where((p) => p['status'] == _filter).toList();

    final centerPin = filteredPins.isNotEmpty ? filteredPins.first : _pins.first;
    final firstLat = (centerPin['lat'] as num).toDouble();
    final firstLng = (centerPin['lng'] as num).toDouble();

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
        // Top 1-Tap Filter Strip (Zero Confusion!)
        Container(
          color: AppColors.card,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterPill('सभी (${_pins.length})', 'all'),
                      _filterPill('🟢 चालू ($runningCount)', 'running'),
                      _filterPill('🟡 ब्रेक ($pausedCount)', 'paused'),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'रिफ्रेश',
                icon: const Icon(Icons.refresh, color: AppColors.darkNavy),
                onPressed: () {
                  _load();
                  if (_activeRoute != null) _refreshActiveRoute();
                },
              ),
            ],
          ),
        ),
        if (_loadingRoute) const LinearProgressIndicator(minHeight: 3),

        // Main Map (Expanded bigger when viewing a route!)
        Expanded(
          flex: _activeRoute != null ? 5 : 3,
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
                      strokeWidth: 7,
                      color: Colors.white,
                    ),
                    Polyline(
                      points: routePoints,
                      strokeWidth: 4.5,
                      color: AppColors.danger,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_activeRoute == null)
                    ...filteredPins.map((p) {
                      final lat = (p['lat'] as num).toDouble();
                      final lng = (p['lng'] as num).toDouble();
                      final st = p['status']?.toString() ?? '';
                      final isRunning = st == 'running';
                      final isPaused = st == 'paused';
                      final bgColor = isRunning
                          ? AppColors.success
                          : isPaused
                              ? AppColors.warning
                              : AppColors.darkNavy;
                      return Marker(
                        point: LatLng(lat, lng),
                        width: 78,
                        height: 54,
                        child: GestureDetector(
                          onTap: () => _openRoute(p),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white, width: 1.5),
                                ),
                                child: Text(
                                  _shortVehLabel(p),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              Icon(Icons.location_on, color: bgColor, size: 22),
                            ],
                          ),
                        ),
                      );
                    }),
                  if (routePoints.isNotEmpty)
                    Marker(
                      point: routePoints.first,
                      width: 36,
                      height: 36,
                      child: const Icon(Icons.play_circle_filled, color: AppColors.success, size: 32),
                    ),
                  if (routePoints.length >= 2)
                    Marker(
                      point: routePoints.last,
                      width: 38,
                      height: 38,
                      child: const Icon(Icons.location_on, color: AppColors.danger, size: 36),
                    ),
                  ...routeStops.map((s) => Marker(
                        point: LatLng((s['lat'] as num).toDouble(), (s['lng'] as num).toDouble()),
                        width: 34,
                        height: 34,
                        child: const Icon(Icons.pause_circle_filled, color: AppColors.warning, size: 28),
                      )),
                ],
              ),
            ],
          ),
        ),

        // Bottom Area: Non-blocking Compact Route Strip OR Vehicle List
        if (_activeRoute != null)
          _buildCompactRouteBar(_activeRoute!, routeStops, routePoints)
        else
          Expanded(
            flex: 2,
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(10),
                itemCount: filteredPins.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final p = filteredPins[i];
                  final st = p['status']?.toString() ?? '';
                  final isRunning = st == 'running';
                  final isPaused = st == 'paused';
                  final lastSeen = _formatLastSeen(p['lastPingAt']?.toString());
                  return AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    onTap: () => _openRoute(p),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: isRunning
                                ? AppColors.successLight
                                : isPaused
                                    ? AppColors.warningLight
                                    : AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _shortVehLabel(p),
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppColors.darkNavy),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${p['vehicleName']} (${p['registrationNo'] ?? ''})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                              Text(
                                '${p['driverName'] ?? '-'} • ${p['pointsCount'] ?? 0} pts • $lastSeen',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        isRunning
                            ? StatusBadge.success('LIVE')
                            : isPaused
                                ? StatusBadge.warning('ब्रेक')
                                : StatusBadge.info('रूट देखें'),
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

  Widget _buildCompactRouteBar(
    Map<String, dynamic> r,
    List<Map<String, dynamic>> stops,
    List<LatLng> pts,
  ) {
    final mobile = r['driverMobile']?.toString();
    final isRunning = r['status'] == 'running';
    final isPaused = r['status'] == 'paused';
    final lastPt = pts.isNotEmpty ? pts.last : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.darkNavy, width: 1.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r['vehicleName']} (${r['registrationNo'] ?? ''})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                    Text(
                      '${r['driverName'] ?? '-'} • दूरी: ${r['distanceKm'] ?? 0} km • स्टॉप: ${stops.length}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              isRunning
                  ? StatusBadge.success('LIVE')
                  : isPaused
                      ? StatusBadge.warning('ब्रेक')
                      : StatusBadge.info('पूरा'),
              IconButton(
                tooltip: 'सभी वाहन',
                icon: const Icon(Icons.close, color: AppColors.darkNavy),
                onPressed: () => setState(() => _activeRoute = null),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (mobile != null && mobile.isNotEmpty) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8)),
                    icon: const Icon(Icons.call, color: AppColors.success, size: 17),
                    label: const Text('कॉल', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () => launchUrl(Uri.parse('tel:$mobile')),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8)),
                  icon: const Icon(Icons.pause_circle_filled, color: AppColors.warning, size: 17),
                  label: Text('स्टॉप (${stops.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  onPressed: () => _showStopsSheet(r),
                ),
              ),
              if (lastPt != null) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.darkNavy,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    icon: const Icon(Icons.navigation, size: 17),
                    label: const Text('Maps', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                    onPressed: () => launchUrl(
                      Uri.parse('https://www.google.com/maps?q=${lastPt.latitude},${lastPt.longitude}'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterPill(String label, String key) {
    final sel = _filter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: sel ? Colors.white : AppColors.darkNavy,
          ),
        ),
        selected: sel,
        selectedColor: AppColors.darkNavy,
        backgroundColor: AppColors.primaryLight,
        onSelected: (_) => setState(() {
          _filter = key;
          _activeRoute = null;
        }),
      ),
    );
  }
}
