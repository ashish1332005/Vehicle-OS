import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../models/party_model.dart';
import '../parties/party_detail_screen.dart';
import 'rent_form_screen.dart';

/// Smart Earnings & Rental Analytics Dashboard (कमाई / किराया):
/// - Calendar + 4 Period Modes: आज | महीना | साल | कस्टम तारीख
/// - Filters: Vehicle Chips, Paid/Due Chips, Village Dropdown & Search
/// - 4 Clean Paper-Register Table Tabs:
///   1. 📅 दिन-वार (Visual Earnings Calendar Heatmap + Day Table -> Tap Day -> Day Work Table -> Tap Client!)
///   2. 🏆 ग्राहक रैंकिंग (#1, #2, #3... -> Tap Client -> Complete Client Work Table with Date Filter!)
///   3. 🏘️ गाँव-वार (Tap Village -> Ranked Clients of that Village!)
///   4. 🚜 गाड़ी / ड्राइवर (Machine & Operator Earnings Comparison Tables!)
class RentListScreen extends StatefulWidget {
  const RentListScreen({super.key});

  @override
  State<RentListScreen> createState() => _RentListScreenState();
}

class _RentListScreenState extends State<RentListScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  String _periodMode = 'month'; // 'day' | 'month' | 'year' | 'custom'
  DateTime _anchor = DateTime.now();
  String _from = '';
  String _to = '';

  String? _vehicleId;
  String? _village;
  String _payFilter = 'all'; // 'all' | 'paid' | 'due'
  final _searchCtrl = TextEditingController();
  bool _filtersExpanded = false;

  bool _loading = true;
  Map<String, dynamic> _totals = {};
  List<String> _villages = [];
  List<Map<String, dynamic>> _byDate = [];
  List<Map<String, dynamic>> _byClient = [];
  List<Map<String, dynamic>> _byVillage = [];
  List<Map<String, dynamic>> _byVehicle = [];
  List<Map<String, dynamic>> _byDriver = [];
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _recomputeRange();
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _recomputeRange() {
    final now = _anchor;
    if (_periodMode == 'day') {
      final d = DateFormat('yyyy-MM-dd').format(now);
      _from = d;
      _to = d;
    } else if (_periodMode == 'month') {
      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(now.year, now.month + 1, 0);
      _from = DateFormat('yyyy-MM-dd').format(start);
      _to = DateFormat('yyyy-MM-dd').format(end);
    } else if (_periodMode == 'year') {
      _from = '${now.year}-01-01';
      _to = '${now.year}-12-31';
    }
  }

  void _shiftAnchor(int delta) {
    setState(() {
      if (_periodMode == 'day') {
        _anchor = _anchor.add(Duration(days: delta));
      } else if (_periodMode == 'month') {
        _anchor = DateTime(_anchor.year, _anchor.month + delta, 1);
      } else if (_periodMode == 'year') {
        _anchor = DateTime(_anchor.year + delta, 1, 1);
      }
      _recomputeRange();
    });
    _load();
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2022),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(
        start: DateTime.tryParse(_from) ?? DateTime(now.year, now.month, 1),
        end: DateTime.tryParse(_to) ?? now,
      ),
    );
    if (picked != null) {
      setState(() {
        _periodMode = 'custom';
        _from = DateFormat('yyyy-MM-dd').format(picked.start);
        _to = DateFormat('yyyy-MM-dd').format(picked.end);
      });
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final query = <String, String>{
        if (_from.isNotEmpty) 'from': _from,
        if (_to.isNotEmpty) 'to': _to,
        if (_vehicleId != null && _vehicleId!.isNotEmpty) 'vehicleId': _vehicleId!,
        if (_village != null && _village!.isNotEmpty) 'village': _village!,
        if (_payFilter != 'all') 'payFilter': _payFilter,
        if (_searchCtrl.text.trim().isNotEmpty) 'search': _searchCtrl.text.trim(),
      };
      final res = await ApiClient.get('/rent/summary', query: query);
      if (!mounted) return;
      setState(() {
        _totals = Map<String, dynamic>.from((res['totals'] as Map?) ?? {});
        _villages = (res['villages'] as List<dynamic>? ?? []).map((e) => e.toString()).toList();
        _byDate = (res['byDate'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _byClient = (res['byClient'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _byVillage = (res['byVillage'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _byVehicle = (res['byVehicle'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _byDriver = (res['byDriver'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _rows = (res['rows'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _fmtHrs(num? minutes) {
    final m = (minutes ?? 0).round();
    if (m <= 0) return '0 मि';
    final h = m ~/ 60;
    final rem = m % 60;
    return h > 0 ? (rem > 0 ? '$h घं $rem मि' : '$h घं') : '$rem मि';
  }

  String _shortK(num val) {
    if (val >= 1000) {
      final k = val / 1000;
      return '₹${k >= 10 ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}k';
    }
    return '₹${val.round()}';
  }

  String _payBadge(String? st, num due, num paid) {
    if (st == 'paid' || due <= 0) return '🟢 मिला';
    if (st == 'partial' || paid > 0) return '🟡 ₹${due.round()} बाकी';
    return '🔴 ₹${due.round()} बाकी';
  }

  Future<void> _sharePeriodSummaryWhatsApp() async {
    final totalAmt = (_totals['totalAmount'] as num?)?.round() ?? 0;
    final totalPaid = (_totals['totalPaid'] as num?)?.round() ?? 0;
    final totalDue = (_totals['totalDue'] as num?)?.round() ?? 0;
    final count = (_totals['count'] as num?)?.round() ?? 0;
    final topClients = _byClient.take(5).map((c) => '#${c['rank']} ${c['name']}${c['village'] != '' ? ' (${c['village']})' : ''}: ₹${c['totalAmount']}').join('\n');

    final msg = [
      '*कमाई रिपोर्ट ($_from → $_to)*',
      if (_village != null) 'गाँव: $_village',
      'कुल काम: $count • कुल समय: ${_fmtHrs(_totals['totalMinutes'] as num?)}',
      '*कुल कमाई: ₹$totalAmt*',
      'मिला पेमेंट: ₹$totalPaid • बाकी: ₹$totalDue',
      if (topClients.isNotEmpty) '\n*टॉप ग्राहक:*\n$topClients',
    ].join('\n');
    await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication);
  }

  /// Opens Complete Day Work Table Sheet for a clicked Date -> tap any client row to drill down into Client Table!
  void _openDayTableSheet(String dateStr) {
    final dayRows = _rows.where((r) => r['date']?.toString() == dateStr).toList();
    final dayTotal = dayRows.fold<int>(0, (s, r) => s + ((r['totalAmount'] as num?)?.round() ?? 0));
    final dayMins = dayRows.fold<int>(0, (s, r) => s + ((r['workMinutes'] as num?)?.round() ?? 0));

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('📅 $dateStr — पूरे दिन का काम (${dayRows.length})',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              Text('कुल समय: ${_fmtHrs(dayMins)}  •  कुल कमाई: ₹$dayTotal  (ग्राहक पर टैप करें)',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              const SizedBox(height: 10),
              if (dayRows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: Text('इस दिन कोई काम दर्ज नहीं है।')),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.darkNavy),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(AppColors.darkNavy),
                            headingRowHeight: 36,
                            dataRowMinHeight: 40,
                            dataRowMaxHeight: 54,
                            columnSpacing: 12,
                            horizontalMargin: 8,
                            columns: const [
                              DataColumn(label: Text('ग्राहक (गाँव)', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(label: Text('गाड़ी / ड्राइवर', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(numeric: true, label: Text('बिल ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                              DataColumn(label: Text('भुगतान', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                            ],
                            rows: [
                              ...dayRows.map((r) => DataRow(
                                    onSelectChanged: (_) {
                                      Navigator.pop(ctx);
                                      _openClientDrillDownSheet(
                                        partyId: r['partyId']?.toString() ?? '',
                                        partyName: r['partyName']?.toString() ?? 'ग्राहक',
                                        village: r['partyVillage']?.toString() ?? '',
                                        mobile: r['partyMobile']?.toString() ?? '',
                                      );
                                    },
                                    cells: [
                                      DataCell(Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(r['partyName']?.toString() ?? '-',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                                          if ((r['partyVillage']?.toString() ?? '').isNotEmpty)
                                            Text(r['partyVillage'].toString(),
                                                style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                                        ],
                                      )),
                                      DataCell(Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(r['vehicleName']?.toString() ?? '-',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                          Text(r['driverName']?.toString() ?? '-',
                                              style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                                        ],
                                      )),
                                      DataCell(Text(r['workDisplay']?.toString() ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
                                      DataCell(Text('₹${r['totalAmount']}',
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.darkNavy))),
                                      DataCell(Text(
                                        _payBadge(r['paymentStatus']?.toString(), (r['dueAmount'] as num?) ?? 0, (r['paidAmount'] as num?) ?? 0),
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                      )),
                                    ],
                                  )),
                              DataRow(
                                color: WidgetStateProperty.all(AppColors.primaryLight),
                                cells: [
                                  const DataCell(Text('कुल योग', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                                  DataCell(Text('${dayRows.length} काम', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                                  DataCell(Text(_fmtHrs(dayMins), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                                  DataCell(Text('₹$dayTotal', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
                                  const DataCell(Text('')),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens Complete Client Work Explorer Table Sheet with its OWN Date Range Filter + Party Khata + WhatsApp!
  Future<void> _openClientDrillDownSheet({
    required String partyId,
    required String partyName,
    String village = '',
    String mobile = '',
  }) async {
    String cFrom = _from;
    String cTo = _to;
    bool loadingClient = true;
    List<Map<String, dynamic>> clientRows = [];
    Map<String, dynamic> clientTotals = {};

    Future<void> loadClient(StateSetter setS, BuildContext sheetCtx) async {
      if (!sheetCtx.mounted) return;
      setS(() => loadingClient = true);
      try {
        final res = await ApiClient.get('/rent/summary', query: {
          if (partyId.isNotEmpty) 'partyId': partyId,
          if (cFrom.isNotEmpty) 'from': cFrom,
          if (cTo.isNotEmpty) 'to': cTo,
        });
        clientRows = (res['rows'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        clientTotals = Map<String, dynamic>.from((res['totals'] as Map?) ?? {});
      } catch (_) {}
      if (sheetCtx.mounted) setS(() => loadingClient = false);
    }

    bool initialized = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          if (!initialized) {
            initialized = true;
            Future.microtask(() => loadClient(setS, ctx));
          }
          final cAmt = (clientTotals['totalAmount'] as num?)?.round() ?? 0;
          final cPaid = (clientTotals['totalPaid'] as num?)?.round() ?? 0;
          final cDue = (clientTotals['totalDue'] as num?)?.round() ?? 0;

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '👤 $partyName${village.isNotEmpty ? ' ($village)' : ''}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  // Client's own Date Range Filter Bar
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                          icon: const Icon(Icons.date_range, size: 16),
                          label: Text(
                            cFrom.isNotEmpty ? '$cFrom → $cTo' : 'सभी तारीख',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDateRangePicker(
                              context: ctx,
                              firstDate: DateTime(2022),
                              lastDate: now.add(const Duration(days: 1)),
                            );
                            if (picked != null) {
                              cFrom = DateFormat('yyyy-MM-dd').format(picked.start);
                              cTo = DateFormat('yyyy-MM-dd').format(picked.end);
                              loadClient(setS, ctx);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: () {
                          cFrom = '';
                          cTo = '';
                          loadClient(setS, ctx);
                        },
                        child: const Text('पूरा इतिहास', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _miniKpi('कुल काम', '₹$cAmt', AppColors.darkNavy, AppColors.primaryLight)),
                      const SizedBox(width: 6),
                      Expanded(child: _miniKpi('मिला', '₹$cPaid', AppColors.success, AppColors.successLight)),
                      const SizedBox(width: 6),
                      Expanded(child: _miniKpi('बाकी', '₹$cDue', AppColors.danger, AppColors.dangerLight)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (loadingClient)
                    const Padding(padding: EdgeInsets.all(24), child: LoadingView())
                  else if (clientRows.isEmpty)
                    const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('इस अवधि में कोई काम नहीं मिला।')))
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.darkNavy),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowColor: WidgetStateProperty.all(AppColors.darkNavy),
                                headingRowHeight: 36,
                                dataRowMinHeight: 38,
                                dataRowMaxHeight: 50,
                                columnSpacing: 12,
                                horizontalMargin: 8,
                                columns: const [
                                  DataColumn(label: Text('तारीख', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(label: Text('गाड़ी', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(label: Text('ड्राइवर', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(label: Text('काम (घं मि)', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(numeric: true, label: Text('बिल ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                  DataColumn(label: Text('स्थिति', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                                ],
                                rows: [
                                  ...clientRows.map((r) => DataRow(cells: [
                                        DataCell(Text(r['date']?.toString() ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                                        DataCell(Text(r['vehicleName']?.toString() ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                                        DataCell(Text(r['driverName']?.toString() ?? '-', style: const TextStyle(fontSize: 11))),
                                        DataCell(Text(r['workDisplay']?.toString() ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
                                        DataCell(Text('₹${r['totalAmount']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                                        DataCell(Text(
                                          _payBadge(r['paymentStatus']?.toString(), (r['dueAmount'] as num?) ?? 0, (r['paidAmount'] as num?) ?? 0),
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                        )),
                                      ])),
                                  DataRow(
                                    color: WidgetStateProperty.all(AppColors.primaryLight),
                                    cells: [
                                      const DataCell(Text('कुल योग', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
                                      DataCell(Text('${clientRows.length} काम', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                                      const DataCell(Text('')),
                                      DataCell(Text(_fmtHrs(clientTotals['totalMinutes'] as num?),
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11))),
                                      DataCell(Text('₹$cAmt', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
                                      DataCell(Text(cDue > 0 ? 'बाकी ₹$cDue' : '🟢 क्लियर',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 11,
                                              color: cDue > 0 ? AppColors.danger : AppColors.success))),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (partyId.isNotEmpty)
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.darkNavy,
                              minimumSize: const Size(0, 46),
                            ),
                            icon: const Icon(Icons.menu_book_outlined, size: 18),
                            label: const Text('पार्टी खाताबही खोलें', style: TextStyle(fontWeight: FontWeight.w900)),
                            onPressed: () {
                              final allParties = context.read<AppDataProvider>().parties;
                              final matched = allParties.where((p) => p.id == partyId);
                              final partyObj = matched.isNotEmpty
                                  ? matched.first
                                  : PartyModel(
                                      id: partyId,
                                      name: partyName,
                                      village: village.isNotEmpty ? village : null,
                                      mobile: mobile.isNotEmpty ? mobile : null,
                                      displayLabel: village.isNotEmpty ? '$partyName ($village)' : partyName,
                                    );
                              Navigator.pop(ctx);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PartyDetailScreen(party: partyObj),
                                ),
                              );
                            },
                          ),
                        ),
                      if (mobile.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            side: const BorderSide(color: AppColors.success),
                          ),
                          icon: const Icon(Icons.chat, color: AppColors.success, size: 18),
                          label: const Text('WhatsApp', style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w800)),
                          onPressed: () {
                            final digits = mobile.replaceAll(RegExp(r'\D'), '');
                            final phone = digits.length == 10 ? '91$digits' : digits;
                            final msg = 'नमस्ते $partyName जी,\nअवधि ($cFrom से $cTo): कुल काम ₹$cAmt, मिला ₹$cPaid, शेष बाकी ₹$cDue।';
                            launchUrl(Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(msg)}'),
                                mode: LaunchMode.externalApplication);
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final totalAmt = (_totals['totalAmount'] as num?)?.round() ?? 0;
    final totalPaid = (_totals['totalPaid'] as num?)?.round() ?? 0;
    final totalDue = (_totals['totalDue'] as num?)?.round() ?? 0;
    final totalCount = (_totals['count'] as num?)?.round() ?? 0;

    final periodTitle = _periodMode == 'day'
        ? DateFormat('dd MMM yyyy').format(_anchor)
        : _periodMode == 'month'
            ? DateFormat('MMMM yyyy').format(_anchor)
            : _periodMode == 'year'
                ? 'साल ${_anchor.year}'
                : '$_from → $_to';

    final hasActiveFilters = _vehicleId != null ||
        _village != null ||
        _payFilter != 'all' ||
        _searchCtrl.text.trim().isNotEmpty;

    return Scaffold(
      body: Column(
        children: [
          // 1. Sleek Collapsible Header (Default Collapsed -> 80% screen for tables!)
          Container(
            color: AppColors.card,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              children: [
                // Always-visible 1-line bar: Date Nav + Filter Toggle (▼/▲) + Add Rent
                Row(
                  children: [
                    if (_periodMode != 'custom')
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(4),
                        icon: const Icon(Icons.chevron_left, size: 22),
                        onPressed: () => _shiftAnchor(-1),
                      ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _filtersExpanded = !_filtersExpanded),
                        child: Text(
                          periodTitle,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                        ),
                      ),
                    ),
                    if (_periodMode != 'custom')
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(4),
                        icon: const Icon(Icons.chevron_right, size: 22),
                        onPressed: () => _shiftAnchor(1),
                      ),
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _filtersExpanded = !_filtersExpanded),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: (_filtersExpanded || hasActiveFilters) ? AppColors.darkNavy : AppColors.background,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.darkNavy.withOpacity(0.25)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              hasActiveFilters ? 'फ़िल्टर •' : 'फ़िल्टर',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: (_filtersExpanded || hasActiveFilters) ? AppColors.primary : AppColors.darkNavy,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _filtersExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                              size: 16,
                              color: (_filtersExpanded || hasActiveFilters) ? AppColors.primary : AppColors.darkNavy,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.darkNavy,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.add, size: 15),
                      label: const Text('किराया', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                      onPressed: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => const RentFormScreen()));
                        _load();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                // Compact 1-Line KPI Strip
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.primaryDark.withOpacity(0.4)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('कुल: ₹$totalAmt',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                            Text('मिला: ₹$totalPaid',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success)),
                            Text('बाकी: ₹$totalDue',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.danger)),
                            Text('($totalCount काम • ${_fmtHrs(_totals['totalMinutes'] as num?)})',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'WhatsApp समरी शेयर',
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.only(left: 6),
                        icon: const Icon(Icons.share, color: AppColors.success, size: 19),
                        onPressed: _sharePeriodSummaryWhatsApp,
                      ),
                    ],
                  ),
                ),

                // Expandable Filter Drawer (Period, Search, Village, Paid/Due, Vehicles)
                if (_filtersExpanded) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _periodChip('day', 'आज'),
                      const SizedBox(width: 6),
                      _periodChip('month', 'महीना'),
                      const SizedBox(width: 6),
                      _periodChip('year', 'साल'),
                      const SizedBox(width: 6),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                            minimumSize: const Size(0, 36),
                            side: BorderSide(color: _periodMode == 'custom' ? AppColors.darkNavy : AppColors.border),
                            backgroundColor: _periodMode == 'custom' ? AppColors.primaryLight : Colors.white,
                          ),
                          icon: const Icon(Icons.date_range, size: 15, color: AppColors.darkNavy),
                          label: const Text('कैलेंडर', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                          onPressed: _pickCustomRange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: 'ग्राहक, गाँव या गाड़ी खोजें...',
                            prefixIcon: const Icon(Icons.search, size: 18),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 16),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      _load();
                                    },
                                  )
                                : null,
                          ),
                          onSubmitted: (_) => _load(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String?>(
                          value: (_village != null && _villages.contains(_village)) ? _village : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          ),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('सभी गाँव', style: TextStyle(fontSize: 12))),
                            ..._villages.map((v) => DropdownMenuItem(
                                  value: v,
                                  child: Text(v, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                )),
                          ],
                          onChanged: (v) {
                            setState(() => _village = v);
                            _load();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _quickChip('सभी', _payFilter == 'all', () {
                          setState(() => _payFilter = 'all');
                          _load();
                        }),
                        _quickChip('🟢 मिला', _payFilter == 'paid', () {
                          setState(() => _payFilter = 'paid');
                          _load();
                        }),
                        _quickChip('🔴 बाकी', _payFilter == 'due', () {
                          setState(() => _payFilter = 'due');
                          _load();
                        }),
                        const SizedBox(width: 6),
                        _quickChip('सभी गाड़ियाँ', _vehicleId == null, () {
                          setState(() => _vehicleId = null);
                          _load();
                        }),
                        ...data.vehicles.map((v) => _quickChip(v.name, _vehicleId == v.id, () {
                              setState(() => _vehicleId = v.id);
                              _load();
                            })),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 2. 4 Clean Unclipped Table Tabs
          Container(
            color: AppColors.darkNavy,
            child: TabBar(
              controller: _tabCtrl,
              indicatorColor: AppColors.primary,
              indicatorWeight: 3,
              labelColor: AppColors.primary,
              unselectedLabelColor: Colors.white70,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
              isScrollable: false,
              tabs: const [
                Tab(text: '📅 दिन'),
                Tab(text: '🏆 ग्राहक'),
                Tab(text: '🏘️ गाँव'),
                Tab(text: '🚜 गाड़ी'),
              ],
            ),
          ),

          // 3. Tab Views
          Expanded(
            child: _loading
                ? const LoadingView(message: 'कमाई हिसाब लोड हो रहा है...')
                : TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _buildDayWiseTab(),
                      _buildClientRankingTab(),
                      _buildVillageWiseTab(),
                      _buildVehicleDriverTab(),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDayWiseTab() {
    final dayAmountMap = <String, int>{};
    for (final d in _byDate) {
      dayAmountMap[d['date']?.toString() ?? ''] = (d['totalAmount'] as num?)?.round() ?? 0;
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
        children: [
          // Visual Monthly Earnings Calendar Heatmap (when in Month mode!)
          if (_periodMode == 'month') ...[
            Builder(builder: (_) {
              final year = _anchor.year;
              final month = _anchor.month;
              final daysInMonth = DateTime(year, month + 1, 0).day;
              final mPrefix = '$year-${month.toString().padLeft(2, '0')}';
              return AppCard(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('🗓️ कमाई कैलेंडर (किसी भी तारीख पर टैप करें)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                    const SizedBox(height: 8),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: 5,
                        crossAxisSpacing: 5,
                        childAspectRatio: 1.0,
                      ),
                      itemCount: daysInMonth,
                      itemBuilder: (_, idx) {
                        final day = idx + 1;
                        final dStr = '$mPrefix-${day.toString().padLeft(2, '0')}';
                        final amt = dayAmountMap[dStr] ?? 0;
                        final hasWork = amt > 0;
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _openDayTableSheet(dStr),
                          child: Container(
                            decoration: BoxDecoration(
                              color: hasWork ? AppColors.primaryLight : AppColors.background,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: hasWork ? AppColors.primaryDark : AppColors.border,
                                width: hasWork ? 1.2 : 0.7,
                              ),
                            ),
                            padding: const EdgeInsets.all(2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('$day',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        color: hasWork ? AppColors.darkNavy : AppColors.textSecondary)),
                                if (hasWork)
                                  FittedBox(
                                    child: Text(
                                      _shortK(amt),
                                      style: const TextStyle(
                                          fontSize: 9, fontWeight: FontWeight.w900, color: AppColors.success),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 10),
          ],

          if (_byDate.isEmpty)
            _emptyPeriodCard('इस अवधि में कोई कमाई दर्ज नहीं है।')
          else
            _tableShell(
              columns: const [
                DataColumn(label: Text('तिथि', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(label: Text('कुल समय', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('कमाई ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('बाकी ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
              ],
              rows: _byDate.map((d) {
                final dStr = d['date']?.toString() ?? '-';
                final due = (d['totalDue'] as num?)?.round() ?? 0;
                return DataRow(
                  onSelectChanged: (_) => _openDayTableSheet(dStr),
                  cells: [
                    DataCell(Text(dStr, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                    DataCell(Text('${d['count']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                    DataCell(Text(_fmtHrs(d['totalMinutes'] as num?), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
                    DataCell(Text('₹${d['totalAmount']}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.success))),
                    DataCell(Text(due > 0 ? '₹$due' : '🟢 0',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: due > 0 ? AppColors.danger : AppColors.success))),
                  ],
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildClientRankingTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
        children: [
          if (_byClient.isEmpty)
            _emptyPeriodCard('इस अवधि में कोई ग्राहक काम नहीं मिला।')
          else
            _tableShell(
              columns: const [
                DataColumn(label: Text('#', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(label: Text('ग्राहक (गाँव)', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('कुल कमाई', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(label: Text('स्थिति', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
              ],
              rows: _byClient.map((c) {
                final rank = c['rank'] ?? 0;
                final due = (c['totalDue'] as num?)?.round() ?? 0;
                final paid = (c['totalPaid'] as num?)?.round() ?? 0;
                return DataRow(
                  onSelectChanged: (_) => _openClientDrillDownSheet(
                    partyId: c['partyId']?.toString() ?? '',
                    partyName: c['name']?.toString() ?? 'ग्राहक',
                    village: c['village']?.toString() ?? '',
                    mobile: c['mobile']?.toString() ?? '',
                  ),
                  cells: [
                    DataCell(Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: rank <= 3 ? AppColors.primary : AppColors.background,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('#$rank', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                    )),
                    DataCell(Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c['name']?.toString() ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                        if ((c['village']?.toString() ?? '').isNotEmpty)
                          Text(c['village'].toString(), style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                      ],
                    )),
                    DataCell(Text('${c['count']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                    DataCell(Text('₹${c['totalAmount']}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.darkNavy))),
                    DataCell(Text(
                      due <= 0 ? '🟢 मिला' : (paid > 0 ? '🟡 ₹$due बाकी' : '🔴 ₹$due बाकी'),
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: due <= 0 ? AppColors.success : AppColors.danger),
                    )),
                  ],
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildVillageWiseTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
        children: [
          if (_byVillage.isEmpty)
            _emptyPeriodCard('इस अवधि में कोई गाँव डेटा नहीं मिला।')
          else
            _tableShell(
              columns: const [
                DataColumn(label: Text('गाँव', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('ग्राहक', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('कमाई ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                DataColumn(numeric: true, label: Text('बाकी ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
              ],
              rows: _byVillage.map((v) {
                final vName = v['village']?.toString() ?? '-';
                final due = (v['totalDue'] as num?)?.round() ?? 0;
                return DataRow(
                  onSelectChanged: (_) {
                    if (vName != 'अन्य / बिना गाँव') {
                      setState(() => _village = vName);
                      _tabCtrl.animateTo(1);
                      _load();
                    }
                  },
                  cells: [
                    DataCell(Text(vName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                    DataCell(Text('${v['clientCount']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                    DataCell(Text('${v['count']}', style: const TextStyle(fontSize: 12))),
                    DataCell(Text('₹${v['totalAmount']}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.success))),
                    DataCell(Text(due > 0 ? '₹$due' : '🟢 0',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: due > 0 ? AppColors.danger : AppColors.success))),
                  ],
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildVehicleDriverTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
        children: [
          if (_byVehicle.isEmpty && _byDriver.isEmpty)
            _emptyPeriodCard('इस अवधि में कोई गाड़ी या ड्राइवर डेटा नहीं मिला।')
          else ...[
            const Text('🚜 गाड़ी के अनुसार कमाई टेबल',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
            const SizedBox(height: 6),
            if (_byVehicle.isEmpty)
              const AppCard(child: Text('कोई गाड़ी डेटा नहीं मिला।'))
            else
              _tableShell(
                columns: const [
                  DataColumn(label: Text('गाड़ी', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(label: Text('समय', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(numeric: true, label: Text('कमाई ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(numeric: true, label: Text('₹/घं', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                ],
                rows: _byVehicle
                    .map((v) => DataRow(cells: [
                          DataCell(Text(v['name']?.toString() ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                          DataCell(Text('${v['count']}', style: const TextStyle(fontSize: 12))),
                          DataCell(Text(_fmtHrs(v['totalMinutes'] as num?), style: const TextStyle(fontSize: 11))),
                          DataCell(Text('₹${v['totalAmount']}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.success))),
                          DataCell(Text('₹${v['revenuePerHour']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                        ]))
                    .toList(),
              ),
            const SizedBox(height: 16),
            const Text('👷 ड्राइवर के अनुसार कमाई टेबल',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
            const SizedBox(height: 6),
            if (_byDriver.isEmpty)
              const AppCard(child: Text('कोई ड्राइवर डेटा नहीं मिला।'))
            else
              _tableShell(
                columns: const [
                  DataColumn(label: Text('ड्राइवर', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(numeric: true, label: Text('काम', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(label: Text('समय', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(numeric: true, label: Text('कमाई ₹', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                  DataColumn(numeric: true, label: Text('₹/घं', style: TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.w900))),
                ],
                rows: _byDriver
                    .map((d) => DataRow(cells: [
                          DataCell(Text(d['name']?.toString() ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                          DataCell(Text('${d['count']}', style: const TextStyle(fontSize: 12))),
                          DataCell(Text(_fmtHrs(d['totalMinutes'] as num?), style: const TextStyle(fontSize: 11))),
                          DataCell(Text('₹${d['totalAmount']}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.success))),
                          DataCell(Text('₹${d['revenuePerHour']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                        ]))
                    .toList(),
              ),
          ],
        ],
      ),
    );
  }

  Widget _emptyPeriodCard(String message) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      child: Column(
        children: [
          const Icon(Icons.receipt_long_outlined, size: 36, color: AppColors.textMuted),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (_periodMode != 'month')
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.darkNavy,
                    minimumSize: const Size(0, 40),
                  ),
                  icon: const Icon(Icons.calendar_month, size: 17),
                  label: const Text('पूरे महीने की कमाई देखें', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                  onPressed: () {
                    setState(() {
                      _periodMode = 'month';
                      _anchor = DateTime.now();
                      _recomputeRange();
                    });
                    _load();
                  },
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('नया किराया जोड़ें', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const RentFormScreen()));
                  _load();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tableShell({required List<DataColumn> columns, required List<DataRow> rows}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.darkNavy, width: 1.1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: MediaQuery.of(context).size.width - 26),
            child: DataTable(
              showCheckboxColumn: false,
              headingRowColor: WidgetStateProperty.all(AppColors.darkNavy),
              headingRowHeight: 38,
              dataRowMinHeight: 42,
              dataRowMaxHeight: 54,
              columnSpacing: 12,
              horizontalMargin: 10,
              columns: columns,
              rows: rows,
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodChip(String mode, String label) {
    final sel = _periodMode == mode;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          setState(() {
            _periodMode = mode;
            _anchor = DateTime.now();
            _recomputeRange();
          });
          _load();
        },
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? AppColors.darkNavy : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: sel ? AppColors.darkNavy : AppColors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: sel ? AppColors.primary : AppColors.darkNavy,
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: selected ? AppColors.primary : AppColors.darkNavy),
        ),
        selected: selected,
        selectedColor: AppColors.darkNavy,
        backgroundColor: Colors.white,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _miniKpi(String label, String value, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withOpacity(0.35)),
      ),
      child: Column(
        children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          FittedBox(
            child: Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: fg)),
          ),
        ],
      ),
    );
  }
}
