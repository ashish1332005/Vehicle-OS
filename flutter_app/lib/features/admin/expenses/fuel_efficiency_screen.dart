import 'package:flutter/material.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/status_badge.dart';

class FuelEfficiencyScreen extends StatefulWidget {
  const FuelEfficiencyScreen({super.key});

  @override
  State<FuelEfficiencyScreen> createState() => _FuelEfficiencyScreenState();
}

class _FuelEfficiencyScreenState extends State<FuelEfficiencyScreen> {
  List<dynamic> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/expenses/fuel-efficiency');
      _rows = res['data'] as List<dynamic>? ?? [];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('डीज़ल एवं माइलेज ट्रैकर')),
      body: _loading
          ? const LoadingView()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (ctx, i) {
                  final r = Map<String, dynamic>.from(_rows[i] as Map);
                  final alert = r['alert']?.toString();
                  return AppCard(
                    borderColor: alert != null ? AppColors.danger : AppColors.border,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${r['vehicleName']} (${r['registrationNo']})',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                            ),
                            alert != null ? StatusBadge.danger('HIGH FUEL') : StatusBadge.success('NORMAL'),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text('कुल डीज़ल: ${r['totalLitres']} L  •  कुल खर्च: ₹${r['totalFuelCost']}'),
                        if (r['avgLitresPerHour'] != null)
                          Text('औसत खपत: ${r['avgLitresPerHour']} L/hr (अपेक्षित: ${r['expectedFuelPerHour'] ?? '-'} L/hr)',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (r['avgKmPerLitre'] != null)
                          Text('माइलेज: ${r['avgKmPerLitre']} km/L (अपेक्षित: ${r['expectedKmPerLitre'] ?? '-'} km/L)',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (alert != null) ...[
                          const SizedBox(height: 6),
                          Text(alert, style: const TextStyle(color: AppColors.danger, fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
