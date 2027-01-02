import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/api_config.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/photo_viewer_dialog.dart';
import '../../core/widgets/status_badge.dart';
import '../../core/widgets/voice_search_field.dart';
import '../../models/timer_model.dart';
import 'driver_bill_settlement_screen.dart';

/// Driver Own Hisab (3 Clean Sub-Tabs — Strictly Driver's OWN data only!):
/// Tab 1: काम व पेमेंट (Date-wise Paid/Unpaid filter + 2-tap Receipt Voucher R-2027/x Red->Green!)
/// Tab 2: मेरे खर्च / डीज़ल (Own uploaded diesel/parts bills with zoomable photo!)
/// Tab 3: कैश जमा (Own cash handovers + clear Cash-in-Hand balance!)
class DriverWorkHistoryScreen extends StatefulWidget {
  final int refreshTick;
  const DriverWorkHistoryScreen({super.key, this.refreshTick = 0});

  @override
  State<DriverWorkHistoryScreen> createState() => _DriverWorkHistoryScreenState();
}

class _DriverWorkHistoryScreenState extends State<DriverWorkHistoryScreen> {
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  String _dateFilter = 'month'; // today | yesterday | month | custom
  String? _customDate;
  String _statusFilter = 'all'; // all | paid | due
  bool _loadingSummary = false;
  Map<String, dynamic> _cashSummary = {};
  List<Map<String, dynamic>> _myPurchases = [];
  List<Map<String, dynamic>> _myExpenses = [];
  List<Map<String, dynamic>> _myHandovers = [];

  @override
  void initState() {
    super.initState();
    _loadMySummary();
  }

  @override
  void didUpdateWidget(covariant DriverWorkHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      context.read<AppDataProvider>().loadTimers();
      _loadMySummary();
    }
  }

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() => _month = DateFormat('yyyy-MM').format(next));
    _loadMySummary();
  }

  Future<void> _loadMySummary() async {
    setState(() => _loadingSummary = true);
    try {
      final res = await ApiClient.get('/drivers/my-summary', query: {'month': _month});
      _cashSummary = res['cashSummary'] is Map ? Map<String, dynamic>.from(res['cashSummary'] as Map) : {};
      _myPurchases = (res['purchases'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _myExpenses = (res['expenses'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _myHandovers = (res['handovers'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {}
    if (mounted) setState(() => _loadingSummary = false);
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('dd MMM, hh:mm a').format(ist);
  }

  String _fmt(dynamic v) => NumberFormat.decimalPattern('en_IN').format(((v as num?)?.toDouble() ?? 0).round());

  String _istDateOf(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('yyyy-MM-dd').format(ist);
  }

  int _calcBill(TimerModel t) {
    final mins = t.totalWorkMinutes > 0 ? t.totalWorkMinutes : (t.durationMinutes ?? 0);
    final gross = t.billingMode == 'per_trip'
        ? (t.tripsCount * t.rate).round()
        : ((mins * t.rate) / 60).round();
    return (gross - t.discountAmount.round()).clamp(0, 99999999);
  }

  Future<void> _openReceiptVoucherDialog(
    TimerModel t,
    AppDataProvider data, {
    List<TimerModel>? allCustomerDueBills,
    int? overridePartyDue,
  }) async {
    final bills = (allCustomerDueBills != null && allCustomerDueBills.isNotEmpty)
        ? (List<TimerModel>.from(allCustomerDueBills)..sort((a, b) => a.startTime.compareTo(b.startTime)))
        : [t];
    final calcDue = bills.fold<int>(
        0, (s, b) => s + (_calcBill(b) - b.paidAmount.round()).clamp(0, 9999999));
    final totalDue = overridePartyDue != null && overridePartyDue > 0 ? overridePartyDue : calcDue;
    final amtCtrl = TextEditingController();
    final narrCtrl = TextEditingController(
      text: bills.length > 1
          ? 'उधार वसूली (${bills.length} बकाया बिल)'
          : 'उधार वसूली (${t.billCode ?? '#${t.serialNo ?? ''}'} - ${_istDateOf(t.startTime)})',
    );
    String mode = 'cash';
    final lang = context.read<AuthProvider>().language;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final typed = double.tryParse(amtCtrl.text.trim()) ?? 0;
          // Live FIFO preview: show driver exactly which oldest bills turn GREEN!
          double rem = typed;
          final previews = bills.map((b) {
            final need = (_calcBill(b) - b.paidAmount.round()).clamp(0, 9999999).toDouble();
            final apply = rem > 0 ? (rem >= need ? need : rem) : 0.0;
            rem = (rem - apply).clamp(0, 99999999);
            final st = apply >= need && need > 0
                ? '🟢 पूरा वसूल'
                : apply > 0
                    ? '🟡 ₹${apply.round()} जमा'
                    : '🔴 बाकी';
            return ('${b.billCode ?? '#${b.serialNo ?? ''}'} (${_istDateOf(b.startTime)})', '₹${need.round()} → $st');
          }).toList();

          return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('🧾 कैश / UPI रसीद काटें', style: TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ग्राहक: ${t.customerName ?? t.partyName ?? '-'} • कुल बाकी: ₹$totalDue',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.danger),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amtCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  decoration: const InputDecoration(
                    labelText: 'आज मिली असली राशि (₹) *',
                    hintText: 'जैसे: 15000',
                  ),
                  onChanged: (_) => setD(() {}),
                ),
                if (totalDue > 0) ...[
                  const SizedBox(height: 6),
                  ActionChip(
                    backgroundColor: AppColors.primaryLight,
                    label: Text('पूरा बाकी ₹$totalDue भरें',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.darkNavy)),
                    onPressed: () => setD(() => amtCtrl.text = '$totalDue'),
                  ),
                ],
                if (bills.length > 1 && typed > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('पुराने बिल अपने आप ऐसे कटेंगे:',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                        const SizedBox(height: 4),
                        ...previews.map((p) => Text('${p.$1}: ${p.$2}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        selected: mode == 'cash',
                        selectedColor: AppColors.success,
                        label: Center(
                          child: Text('💵 नकद (Cash)',
                              style: TextStyle(color: mode == 'cash' ? Colors.white : AppColors.darkNavy, fontWeight: FontWeight.w800)),
                        ),
                        onSelected: (_) => setD(() => mode = 'cash'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        selected: mode == 'upi',
                        selectedColor: AppColors.darkNavy,
                        label: Center(
                          child: Text('📱 ऑनलाइन UPI',
                              style: TextStyle(color: mode == 'upi' ? AppColors.primary : AppColors.darkNavy, fontWeight: FontWeight.w800)),
                        ),
                        onSelected: (_) => setD(() => mode = 'upi'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                VoiceSearchField(
                  controller: narrCtrl,
                  language: lang,
                  hintText: 'बोलकर विवरण (Narration) लिखें...',
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
              onPressed: typed > 0 ? () => Navigator.pop(ctx, true) : null,
              child: Text(typed > 0 ? '₹${typed.round()} रसीद काटें ✓' : 'राशि लिखें',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        );
        },
      ),
    );

    final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
    if (ok != true || amt <= 0) return;

    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final linkedIds = bills.map((b) => b.id).toList();
    final partyId = t.partyId;
    if (partyId == null || partyId.isEmpty) {
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DriverBillSettlementScreen(timerId: t.id, initialTimer: t)),
        );
        await Future.wait([data.loadTimers(), _loadMySummary()]);
      }
      return;
    }

    try {
      final res = await ApiClient.post('/parties/$partyId/payments', body: {
        'date': today,
        'amount': amt,
        'paymentMode': mode,
        'narration': narrCtrl.text.trim(),
        'linkedTimerIds': linkedIds,
      });
      final rNo = res['receiptNo']?.toString() ?? 'जारी';
      final waUrl = res['whatsappUrl']?.toString();
      await Future.wait([data.loadTimers(), _loadMySummary()]);
      if (mounted) {
        VoiceService.speak('रसीद नंबर $rNo कट गई है और बिल हरा हो गया है।', language: lang);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('रसीद $rNo जारी हुई — बिल हरा (वसूल ✓) हो गया!'),
            backgroundColor: AppColors.success,
            action: waUrl != null
                ? SnackBarAction(
                    label: 'WhatsApp',
                    textColor: AppColors.primary,
                    onPressed: () => launchUrl(Uri.parse(waUrl), mode: LaunchMode.externalApplication),
                  )
                : null,
          ),
        );
      }
    } catch (_) {
      // Offline fallback: save receipt locally with today's exact date + all due bill IDs!
      await OfflineSyncService.enqueue('receipts', {
        'date': today,
        'partyId': partyId,
        'amount': amt,
        'paymentMode': mode,
        'narration': narrCtrl.text.trim(),
        'linkedTimerIds': bills.map((b) => b.id).toList(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ऑफलाइन रसीद सेव हो गई — नेट आते ही सिंक होकर बिल हरा हो जाएगा ✓'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    }
  }

  void _showPhoto(String rawUrl) {
    showFullPhotoDialog(context, rawUrl, title: 'बिल / पर्ची फोटो');
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final driverId = context.watch<AuthProvider>().user?.driverId;
    final myTimers = data.timers
        .where((t) => driverId == null || t.driverId == driverId)
        .toList();
    final dt = DateTime.parse('$_month-01');
    final allCollected = ((_cashSummary['allTimeCashCollected'] ?? _cashSummary['totalCashCollected'] ?? 0) as num).toDouble();
    final allHanded = ((_cashSummary['allTimeHandedOver'] ?? _cashSummary['totalHandedOver'] ?? 0) as num).toDouble();
    final cashInHand = ((_cashSummary['cashInHand'] as num?)?.toDouble() ?? 0);

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          // Month Switcher + Ultra-Simple 3-Box Cash Strip (Zero Confusion!)
          Container(
            color: AppColors.darkNavy,
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => _shiftMonth(-1),
                      icon: const Icon(Icons.chevron_left, color: Colors.white),
                    ),
                    Text(
                      DateFormat('MMMM yyyy').format(dt),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.primary),
                    ),
                    IconButton(
                      onPressed: () => _shiftMonth(1),
                      icon: const Icon(Icons.chevron_right, color: Colors.white),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            const Text('💵 मिला कैश',
                                style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('₹${_fmt(allCollected)}',
                                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            const Text('✅ मालिक को दिया',
                                style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('₹${_fmt(allHanded)}',
                                  style: const TextStyle(color: AppColors.successLight, fontSize: 14, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: cashInHand > 0 ? AppColors.primary : Colors.white10,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            Text('🖐️ मेरे पास',
                                style: TextStyle(
                                    color: cashInHand > 0 ? AppColors.darkNavy : Colors.white70,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('₹${_fmt(cashInHand)}',
                                  style: TextStyle(
                                      color: cashInHand > 0 ? AppColors.darkNavy : AppColors.successLight,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const TabBar(
                  indicatorColor: AppColors.primary,
                  labelColor: AppColors.primary,
                  unselectedLabelColor: Colors.white70,
                  labelStyle: TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                  tabs: [
                    Tab(text: 'काम व पेमेंट'),
                    Tab(text: 'मेरे खर्च/डीज़ल'),
                    Tab(text: 'कैश जमा'),
                  ],
                ),
              ],
            ),
          ),
          if (_loadingSummary) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: TabBarView(
              children: [
                _buildJobsAndPaymentsTab(myTimers, data),
                _buildMyExpensesTab(),
                _buildMyHandoversTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Clean 2-Level Customer-Grouped Receipt Book (Zero messy long lists!):
  /// Level 1: Village Dropdown + Search + Optional Date -> 1-line Customer cards
  /// Level 2: Tap 1 customer -> ONLY that customer's due bills with checkboxes + Smart Auto-Split Receipt!
  Future<void> _openCustomerDueReceiptBook(List<TimerModel> myTimers, AppDataProvider data) async {
    final allDue = myTimers.where((t) {
      if (t.isActive) return false;
      final isPaid = t.paymentStatus == 'paid_cash' || t.paymentStatus == 'paid_online';
      return !isPaid && _calcBill(t) > t.paidAmount.round();
    }).toList();

    if (allDue.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('अभी कोई बकाया (Due) बिल नहीं है ✓'), backgroundColor: AppColors.success),
      );
      return;
    }

    String selectedVillage = 'ALL';
    String searchQ = '';
    String? filterDate;
    final searchCtrl = TextEditingController();
    final villages = allDue
        .map((t) => (t.customerVillage ?? '').trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final filtered = allDue.where((t) {
            if (selectedVillage != 'ALL' && (t.customerVillage ?? '').trim() != selectedVillage) return false;
            if (filterDate != null && _istDateOf(t.startTime) != filterDate) return false;
            if (searchQ.trim().isNotEmpty) {
              final q = searchQ.trim().toLowerCase();
              final n = (t.customerName ?? t.partyName ?? '').toLowerCase();
              final v = (t.customerVillage ?? '').toLowerCase();
              if (!n.contains(q) && !v.contains(q)) return false;
            }
            return true;
          }).toList();

          // Group by customer key so list stays super compact!
          final Map<String, List<TimerModel>> grouped = {};
          for (final t in filtered) {
            final key = t.partyId?.isNotEmpty == true ? t.partyId! : (t.customerName ?? t.partyName ?? t.id);
            grouped.putIfAbsent(key, () => []).add(t);
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.82,
            maxChildSize: 0.94,
            builder: (_, scrollCtrl) => Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('🧾 बकाया वसूली (रसीद बुक)',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkNavy)),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: VoiceSearchField(
                          controller: searchCtrl,
                          language: context.read<AuthProvider>().language,
                          hintText: 'ग्राहक नाम या गाँव बोलें...',
                          onChanged: (v) => setS(() => searchQ = v),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text(filterDate != null ? filterDate!.substring(5) : 'तारीख़',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        onPressed: () async {
                          if (filterDate != null) {
                            setS(() => filterDate = null);
                            return;
                          }
                          final p = await showDatePicker(
                            context: ctx,
                            initialDate: DateTime.now(),
                            firstDate: DateTime(2023),
                            lastDate: DateTime.now(),
                          );
                          if (p != null) setS(() => filterDate = DateFormat('yyyy-MM-dd').format(p));
                        },
                      ),
                    ],
                  ),
                  if (villages.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedVillage,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'गाँव चुनें (Dropdown)',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: [
                        const DropdownMenuItem(value: 'ALL', child: Text('सभी गाँव')),
                        ...villages.map((v) => DropdownMenuItem(value: v, child: Text(v))),
                      ],
                      onChanged: (v) => setS(() => selectedVillage = v ?? 'ALL'),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Expanded(
                    child: grouped.isEmpty
                        ? const Center(child: Text('इस फ़िल्टर में कोई बकाया ग्राहक नहीं मिला।'))
                        : ListView(
                            controller: scrollCtrl,
                            children: grouped.entries.map((entry) {
                              final bills = entry.value;
                              final first = bills.first;
                              final matchedParty = data.parties.where((p) => p.id == first.partyId).firstOrNull;
                              // Use live Admin Party.dueAmount when linked so Driver & Admin ALWAYS show 100% identical balance!
                              if (matchedParty != null && matchedParty.dueAmount <= 0) {
                                return const SizedBox.shrink();
                              }
                              final name = matchedParty?.name ??
                                  ((first.customerName?.isNotEmpty == true)
                                      ? first.customerName!
                                      : (first.partyName ?? 'ग्राहक'));
                              final village = (matchedParty?.village?.isNotEmpty == true)
                                  ? matchedParty!.village!
                                  : (first.customerVillage ?? '');
                              final timerDue = bills.fold<int>(
                                  0, (s, b) => s + (_calcBill(b) - b.paidAmount.round()).clamp(0, 9999999));
                              final totalDue = matchedParty != null ? matchedParty.dueAmount.round() : timerDue;

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: AppCard(
                                  borderColor: AppColors.danger,
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    _openReceiptVoucherDialog(
                                      bills.first,
                                      data,
                                      allCustomerDueBills: bills,
                                      overridePartyDue: totalDue,
                                    );
                                  },
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: AppColors.dangerLight,
                                        child: Text(
                                          name.isNotEmpty ? name[0].toUpperCase() : 'G',
                                          style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w900),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                                            Text(
                                              '${village.isNotEmpty ? "$village • " : ""}${bills.length} बिल बाकी',
                                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text('₹${_fmt(totalDue)}',
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.danger)),
                                      const SizedBox(width: 4),
                                      const Icon(Icons.chevron_right, color: AppColors.danger),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildJobsAndPaymentsTab(List<TimerModel> myTimers, AppDataProvider data) {
    final nowIst = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final todayStr = DateFormat('yyyy-MM-dd').format(nowIst);
    final yesterdayStr = DateFormat('yyyy-MM-dd').format(nowIst.subtract(const Duration(days: 1)));

    final filtered = myTimers.where((t) {
      final d = _istDateOf(t.startTime);
      if (_dateFilter == 'today' && d != todayStr) return false;
      if (_dateFilter == 'yesterday' && d != yesterdayStr) return false;
      if (_dateFilter == 'custom' && _customDate != null && d != _customDate) return false;
      if (_dateFilter == 'month' && !d.startsWith(_month)) return false;

      final isPaid = t.paymentStatus == 'paid_cash' || t.paymentStatus == 'paid_online';
      if (_statusFilter == 'paid' && !isPaid) return false;
      if (_statusFilter == 'due' && (isPaid || t.isActive)) return false;
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([data.loadTimers(), _loadMySummary()]);
      },
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // 1-Tap Dedicated Receipt Book Button (2-Level Customer Drill-Down!)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.darkNavy,
              minimumSize: const Size(double.infinity, 46),
            ),
            icon: const Icon(Icons.receipt_long_rounded, size: 20),
            label: const Text('🧾 बकाया वसूली (रसीद बुक खोलें)',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
            onPressed: () => _openCustomerDueReceiptBook(myTimers, data),
          ),
          const SizedBox(height: 8),
          // Date-Wise Filter Bar
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ('today', 'आज'),
                ('yesterday', 'कल'),
                ('month', 'यह महीना'),
                ('custom', _customDate != null ? '📅 $_customDate' : '📅 तारीख चुनें'),
              ].map((f) {
                final sel = _dateFilter == f.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: sel,
                    selectedColor: AppColors.primary,
                    label: Text(
                      f.$2,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: sel ? AppColors.darkNavy : AppColors.text),
                    ),
                    onSelected: (_) async {
                      if (f.$1 == 'custom') {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: DateTime.now(),
                          firstDate: DateTime(2023),
                          lastDate: DateTime.now().add(const Duration(days: 7)),
                        );
                        if (picked != null) {
                          setState(() {
                            _dateFilter = 'custom';
                            _customDate = DateFormat('yyyy-MM-dd').format(picked);
                          });
                        }
                      } else {
                        setState(() => _dateFilter = f.$1);
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 6),
          // Paid / Unpaid Filter Bar
          Row(
            children: [
              ('all', 'सभी (${filtered.length})'),
              ('paid', '🟢 पैसे मिले'),
              ('due', '🔴 बाकी'),
            ].map((s) {
              final sel = _statusFilter == s.$1;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                    selected: sel,
                    selectedColor: AppColors.darkNavy,
                    label: Center(
                      child: Text(
                        s.$2,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: sel ? AppColors.primary : AppColors.text),
                      ),
                    ),
                    onSelected: (_) => setState(() => _statusFilter = s.$1),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            const AppCard(child: Text('इस फ़िल्टर में कोई बिल नहीं मिला।'))
          else
            ...filtered.map((t) {
              final custLabel = (t.customerName?.isNotEmpty == true) ? t.customerName! : (t.partyName ?? '-');
              final isPaid = t.paymentStatus == 'paid_cash' || t.paymentStatus == 'paid_online';
              final isDue = t.paymentStatus == 'due' || t.paymentStatus == 'partial';
              final billTag = t.billCode ?? (t.serialNo != null ? '#${t.serialNo}' : '');
              final billTotal = _calcBill(t);
              final dueAmt = (billTotal - t.paidAmount.round()).clamp(0, 9999999);

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  borderColor: isPaid ? AppColors.success : (isDue ? AppColors.danger : AppColors.border),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$custLabel${billTag.isNotEmpty ? ' ($billTag)' : ''}',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  '${t.vehicleName} • ${_formatIstTime(t.startTime)}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                Text(
                                  '${t.billingMode == 'per_trip' ? 'फेरे: ${t.tripsCount}' : 'काम: ${t.isActive ? "चालू" : t.formattedDuration}'} • बिल: ₹${_fmt(billTotal)}',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                                ),
                                if (t.paidAmount > 0)
                                  Text(
                                    'पेमेंट मिला: ₹${_fmt(t.paidAmount)} (${t.paidMode == 'upi' ? 'ऑनलाइन UPI' : 'नकद'})${t.paidDate != null && t.paidDate!.isNotEmpty ? ' • ${t.paidDate} को मिला' : ''}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success),
                                  ),
                                if (!isPaid && !t.isActive && dueAmt > 0)
                                  Text(
                                    'बाकी लेना: ₹${_fmt(dueAmt)}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.danger),
                                  ),
                              ],
                            ),
                          ),
                          if (t.isActive)
                            StatusBadge.success(t.isPaused ? 'ब्रेक' : 'चालू')
                          else if (isPaid)
                            StatusBadge.success(t.paymentStatus == 'paid_online' ? 'UPI ✓' : 'कैश ✓')
                          else if (isDue)
                            StatusBadge.danger('बाकी')
                          else
                            StatusBadge.warning('बिल बाकी'),
                        ],
                      ),
                      if (!t.isActive) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (isDue) ...[
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.success,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 42),
                                  ),
                                  icon: const Icon(Icons.receipt_long, size: 18),
                                  label: const Text('🧾 रसीद काटें', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                                  onPressed: () => _openReceiptVoucherDialog(t, data),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                                icon: const Icon(Icons.description_outlined, size: 17, color: AppColors.darkNavy),
                                label: Text(
                                  t.paymentStatus == 'unpaid' ? 'बिल सेव करें' : 'बिल देखें',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                ),
                                onPressed: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => DriverBillSettlementScreen(timerId: t.id, initialTimer: t),
                                    ),
                                  );
                                  if (mounted) {
                                    await Future.wait([data.loadTimers(), _loadMySummary()]);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildMyExpensesTab() {
    final allItems = [
      ..._myPurchases.map((p) => {
            'date': p['date'],
            'title': '${p['supplierName'] ?? p['shopName'] ?? '-'} • ${p['itemDescription'] ?? '-'}',
            'subtitle': '${p['vehicleName'] ?? '-'}${p['fuelLitres'] != null ? ' • ${p['fuelLitres']}L' : ''}',
            'amount': p['billedAmount'],
            'isCash': p['isCashPurchase'] == true,
            'photoUrl': p['billPhotoUrl'],
          }),
      ..._myExpenses.map((e) => {
            'date': e['date'],
            'title': '${e['vendorName'] ?? e['categoryKey'] ?? 'खर्च'}',
            'subtitle': '${e['vehicleName'] ?? '-'} • ${e['description'] ?? ''}',
            'amount': e['amount'],
            'isCash': true,
            'photoUrl': null,
          }),
    ];

    return RefreshIndicator(
      onRefresh: _loadMySummary,
      child: allItems.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [AppCard(child: Text('इस महीने आपका कोई डीज़ल या पार्ट्स खर्च दर्ज नहीं है।'))],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: allItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final it = allItems[i];
                final photo = it['photoUrl']?.toString();
                final amt = (it['amount'] as num?)?.toDouble();
                return AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it['title']?.toString() ?? '-',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                            Text('${it['date'] ?? '-'} • ${it['subtitle'] ?? ''}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                            Text(
                              it['isCash'] == true ? '💵 नकद दिया' : '📒 पंप / दुकान खाते में (उधार)',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      if (amt != null && amt > 0)
                        Text('₹${_fmt(amt)}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy))
                      else
                        StatusBadge.warning('बाकी बिल'),
                      if (photo != null && photo.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.photo_camera_back, color: AppColors.darkNavy),
                          onPressed: () => _showPhoto(photo),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildMyHandoversTab() {
    return RefreshIndicator(
      onRefresh: _loadMySummary,
      child: _myHandovers.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: const [AppCard(child: Text('इस महीने कोई कैश जमा (Handover) दर्ज नहीं है।'))],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _myHandovers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final h = _myHandovers[i];
                return AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user, color: AppColors.success, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${h['receiverName'] ?? 'मालिक'} को जमा',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                            Text('${h['date'] ?? '-'} • ${h['paymentMode'] ?? 'cash'}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      Text(
                        '₹${_fmt(h['amount'])}',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.success),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
