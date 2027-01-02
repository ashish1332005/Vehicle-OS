import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/voice_search_field.dart';
import '../../../models/party_model.dart';
import '../rent/rent_form_screen.dart';
import 'party_form_screen.dart';

class PartyDetailScreen extends StatefulWidget {
  final PartyModel party;
  const PartyDetailScreen({super.key, required this.party});

  @override
  State<PartyDetailScreen> createState() => _PartyDetailScreenState();
}

class _PartyDetailScreenState extends State<PartyDetailScreen> {
  List<dynamic> _timeline = [];
  List<Map<String, dynamic>> _dueTimers = [];
  List<Map<String, dynamic>> _printableTimers = [];
  late PartyModel _party;
  String? _followUpDate;
  String? _followUpNote;
  String _ledgerQuery = '';
  final _ledgerSearchCtrl = TextEditingController();
  bool _loading = true;

  @override
  void dispose() {
    _ledgerSearchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _party = widget.party;
    _loadLedger();
  }

  Future<void> _loadLedger() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/parties/${_party.id}/ledger');
      final pMap = Map<String, dynamic>.from(res['party'] as Map);
      _party = PartyModel.fromJson(pMap);
      _followUpDate = pMap['followUpDate']?.toString();
      _followUpNote = pMap['followUpNote']?.toString();
      _timeline = res['timeline'] as List<dynamic>? ?? [];
      _dueTimers = (res['dueTimers'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _printableTimers = (res['printableTimers'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _receivePayment() async {
    final amountCtrl = TextEditingController();
    final narrCtrl = TextEditingController();
    String mode = 'cash';
    String? collectorDriverId;
    final selectedTimerIds = _dueTimers.map((t) => t['id'].toString()).toSet();
    final drivers = context.read<AppDataProvider>().drivers;
    final lang = context.read<AuthProvider>().language;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final typedAmt = double.tryParse(amountCtrl.text.trim()) ?? 0;
          return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('🧾 पेमेंट लें व रसीद काटें'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_dueTimers.isNotEmpty) ...[
                  const Text('बकाया बिल चुनें (पुराने से नए ऑटो-एडजस्ट होंगे):',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.danger)),
                  const SizedBox(height: 4),
                  ..._dueTimers.map((dt) {
                    final tid = dt['id'].toString();
                    final checked = selectedTimerIds.contains(tid);
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: checked,
                      title: Text(
                        '${dt['billCode'] ?? ''} • ${dt['date'] ?? ''}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text('बाकी: ₹${dt['dueAmount'] ?? 0}',
                          style: const TextStyle(fontSize: 11, color: AppColors.danger)),
                      onChanged: (v) {
                        setD(() {
                          if (v == true) {
                            selectedTimerIds.add(tid);
                          } else {
                            selectedTimerIds.remove(tid);
                          }
                        });
                      },
                    );
                  }),
                  const Divider(height: 10),
                ],
                TextField(
                  controller: amountCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  decoration: InputDecoration(
                    labelText: 'आज मिली असली राशि (₹) *',
                    hintText: 'जैसे: 15000',
                    helperText: 'कुल बाकी: ₹${_party.dueAmount.round()}',
                  ),
                  onChanged: (_) => setD(() {}),
                ),
                if (_party.dueAmount > 0) ...[
                  const SizedBox(height: 6),
                  ActionChip(
                    backgroundColor: AppColors.primaryLight,
                    label: Text(
                      'पूरा बाकी ₹${_party.dueAmount.round()} भरें',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppColors.darkNavy),
                    ),
                    onPressed: () => setD(() => amountCtrl.text = _party.dueAmount.round().toString()),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: mode,
                  decoration: const InputDecoration(labelText: 'माध्यम'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('💵 नकद (Cash)')),
                    DropdownMenuItem(value: 'upi', child: Text('📱 ऑनलाइन (UPI)')),
                    DropdownMenuItem(value: 'bank', child: Text('🏦 बैंक (Bank)')),
                  ],
                  onChanged: (v) => setD(() => mode = v ?? 'cash'),
                ),
                if (drivers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    value: collectorDriverId,
                    decoration: const InputDecoration(labelText: 'किसने वसूला? (वैकल्पिक)'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Admin / मालिक')),
                      ...drivers.map((d) => DropdownMenuItem(value: d.id, child: Text('ड्राइवर: ${d.name}'))),
                    ],
                    onChanged: (v) => setD(() => collectorDriverId = v),
                  ),
                ],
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
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: Colors.white,
                minimumSize: const Size(120, 44),
              ),
              onPressed: typedAmt > 0 ? () => Navigator.pop(ctx, true) : null,
              child: Text(typedAmt > 0 ? '₹${typedAmt.round()} रसीद काटें ✓' : 'राशि लिखें'),
            ),
          ],
        );
        },
      ),
    );
    if (ok == true && (double.tryParse(amountCtrl.text.trim()) ?? 0) > 0) {
      final res = await ApiClient.post('/parties/${_party.id}/payments', body: {
        'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'amount': double.parse(amountCtrl.text.trim()),
        'paymentMode': mode,
        if (narrCtrl.text.trim().isNotEmpty) 'narration': narrCtrl.text.trim(),
        if (collectorDriverId != null) 'collectedByDriverId': collectorDriverId,
        if (selectedTimerIds.isNotEmpty) 'linkedTimerIds': selectedTimerIds.toList(),
      });
      final rNo = res['receiptNo']?.toString() ?? '';
      final waUrl = res['whatsappUrl']?.toString();
      await _loadLedger();
      if (mounted) {
        await context.read<AppDataProvider>().loadParties();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('रसीद ${rNo.isNotEmpty ? rNo : ''} जारी हुई व खाता अपडेट हो गया ✓'),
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
    }
  }

  Future<void> _sendWhatsApp() async {
    final lang = context.read<AuthProvider>().language;
    final res = await ApiClient.get('/parties/${_party.id}/whatsapp-statement', query: {'lang': lang});
    final url = (res['data'] as Map)['whatsappUrl']?.toString();
    if (url != null) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _showUpiQr() async {
    try {
      final res = await ApiClient.get('/parties/${_party.id}/whatsapp-statement', query: {'lang': 'hi'});
      final upiLink = (res['data'] as Map)['upiLink']?.toString() ?? '';
      if (upiLink.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('पहले सेटिंग्स में UPI ID जोड़ें या बकाया राशि 0 से अधिक होनी चाहिए।'),
              backgroundColor: AppColors.warning,
            ),
          );
        }
        return;
      }
      final qrUrl = 'https://api.qrserver.com/v1/create-qr-code/?size=280x280&data=${Uri.encodeComponent(upiLink)}';
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('UPI QR — ${_party.name}', textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'बकाया रकम: ₹${_party.dueAmount.toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  qrUrl,
                  width: 220,
                  height: 220,
                  loadingBuilder: (_, child, progress) =>
                      progress == null ? child : const SizedBox(height: 220, child: Center(child: CircularProgressIndicator())),
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('QR लोड नहीं हुआ, इंटरनेट जांचें।'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text('ग्राहक किसी भी PhonePe / GPay / Paytm से स्कैन कर सकता है',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('बंद करें')),
            ElevatedButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('UPI ऐप खोलें'),
              onPressed: () => launchUrl(Uri.parse(upiLink), mode: LaunchMode.externalApplication),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _setFollowUpDate() async {
    final now = DateTime.now();
    final firstAllowed = now.subtract(const Duration(days: 1));
    final parsed = _followUpDate != null ? DateTime.tryParse(_followUpDate!) : null;
    final initial = (parsed != null && !parsed.isBefore(firstAllowed))
        ? parsed
        : now.add(const Duration(days: 3));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstAllowed,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    final dateStr = DateFormat('yyyy-MM-dd').format(picked);
    final noteCtrl = TextEditingController(text: _followUpNote ?? '');
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('भुगतान तकादा: $dateStr'),
        content: TextField(
          controller: noteCtrl,
          decoration: const InputDecoration(labelText: 'नोट (वैकल्पिक — उदा. कॉल करके याद दिलाएं)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('सेव')),
        ],
      ),
    );
    if (ok == true) {
      await ApiClient.put('/parties/${_party.id}', body: {
        'followUpDate': dateStr,
        'followUpNote': noteCtrl.text.trim(),
      });
      await _loadLedger();
      if (mounted) {
        await context.read<AppDataProvider>().loadAlerts();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('भुगतान तारीख $dateStr सेव हो गई!'), backgroundColor: AppColors.success),
        );
      }
    }
  }

  Future<void> _clearFollowUpDate() async {
    await ApiClient.put('/parties/${_party.id}', body: {'followUpDate': null, 'followUpNote': null});
    await _loadLedger();
    if (mounted) await context.read<AppDataProvider>().loadAlerts();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_party.name),
        actions: [
          IconButton(
            tooltip: 'Edit Party',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PartyFormScreen(party: _party)),
              );
              await _loadLedger();
            },
          ),
          IconButton(
            tooltip: 'Delete (Backup)',
            icon: const Icon(Icons.delete_outline, color: AppColors.danger),
            onPressed: () async {
              final deleted = await deleteWithBackup(
                context,
                apiPath: '/parties/${_party.id}',
                entityType: 'party',
                originalId: _party.id,
                label: _party.name,
                onSuccess: () => context.read<AppDataProvider>().loadParties(),
              );
              if (deleted && mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_party.displayLabel, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('कुल काम: ₹${_party.totalWork.toStringAsFixed(0)}'),
                          Text('कुल जमा: ₹${_party.totalPaid.toStringAsFixed(0)}'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'बकाया रकम (Due): ₹${_party.dueAmount.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: _party.dueAmount > 0 ? AppColors.danger : AppColors.success,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // 1-TAP ADD NEW BILL DIRECTLY INSIDE PARTY SCREEN!
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.darkNavy,
                          minimumSize: const Size(double.infinity, 48),
                        ),
                        icon: const Icon(Icons.add_circle_outline, size: 22),
                        label: const Text('+ नया बिल / काम जोड़ें',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RentFormScreen(preselectedPartyId: _party.id),
                            ),
                          );
                          await _loadLedger();
                          if (mounted) await context.read<AppDataProvider>().loadParties();
                        },
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              icon: const Icon(Icons.receipt_long),
                              label: const Text('पेमेंट / रसीद'),
                              onPressed: _receivePayment,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                              icon: const Icon(Icons.chat),
                              label: const Text('WhatsApp'),
                              onPressed: _sendWhatsApp,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                              icon: const Icon(Icons.qr_code_2, color: AppColors.darkNavy),
                              label: const Text('UPI QR'),
                              onPressed: _showUpiQr,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                              icon: const Icon(Icons.picture_as_pdf, color: AppColors.danger),
                              label: const Text('PDF बिल'),
                              onPressed: () async {
                                final token = await StorageService.getToken() ?? '';
                                final url = '${ApiConfig.apiRoot}/parties/${_party.id}/statement-pdf?token=$token';
                                await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_printableTimers.isNotEmpty) ...[
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.darkNavy,
                              foregroundColor: AppColors.primary,
                              minimumSize: const Size(0, 44),
                            ),
                            icon: const Icon(Icons.checklist_rounded, size: 19),
                            label: Text('🖨️ बिल चुनकर प्रिंट करें (${_printableTimers.length} बिल)',
                                style: const TextStyle(fontWeight: FontWeight.w900)),
                            onPressed: _openPartyBatchPrintSheet,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: (_followUpDate != null && _followUpDate!.isNotEmpty)
                              ? AppColors.primaryLight
                              : AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.event_available, size: 18, color: AppColors.darkNavy),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                (_followUpDate != null && _followUpDate!.isNotEmpty)
                                    ? 'तकादा तारीख: $_followUpDate${(_followUpNote?.isNotEmpty == true) ? " • $_followUpNote" : ""}'
                                    : 'भुगतान तकादा तारीख तय नहीं है',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (_followUpDate != null && _followUpDate!.isNotEmpty)
                              IconButton(
                                tooltip: 'Clear',
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.only(right: 4),
                                icon: const Icon(Icons.close, size: 16, color: AppColors.danger),
                                onPressed: _clearFollowUpDate,
                              ),
                            TextButton(
                              onPressed: _setFollowUpDate,
                              child: Text(_followUpDate != null ? 'बदलें' : 'तारीख तय करें',
                                  style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_party.isWalkIn) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 44)),
                    icon: const Icon(Icons.person_add_alt_1, color: AppColors.darkNavy),
                    label: const Text('👤 पक्की पार्टी (रेगुलर खाता) में बदलें',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    onPressed: () async {
                      await ApiClient.put('/parties/${_party.id}', body: {'isWalkIn': false});
                      await _loadLedger();
                      if (mounted) {
                        await context.read<AppDataProvider>().loadParties();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('पक्की पार्टी में बदल गया ✓'), backgroundColor: AppColors.success),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                ] else ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 42)),
                    icon: const Icon(Icons.payments_outlined, color: AppColors.darkNavy),
                    label: const Text('💵 रोकड़ी ग्राहक (Walk-in Cash) में भेजें',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    onPressed: () async {
                      await ApiClient.put('/parties/${_party.id}', body: {'isWalkIn': true});
                      await _loadLedger();
                      if (mounted) {
                        await context.read<AppDataProvider>().loadParties();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('रोकड़ी ग्राहक टैब में भेज दिया गया ✓'), backgroundColor: AppColors.success),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                const Text('खाता-बही (Ledger Timeline)',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(
                  controller: _ledgerSearchCtrl,
                  decoration: const InputDecoration(
                    hintText: 'तारीख़, विवरण या रसीद नंबर से खोजें...',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _ledgerQuery = v),
                ),
                const SizedBox(height: 8),
                ..._timeline.where((item) {
                  final q = _ledgerQuery.trim().toLowerCase();
                  if (q.isEmpty) return true;
                  final r = Map<String, dynamic>.from(item as Map);
                  return (r['description']?.toString().toLowerCase().contains(q) ?? false) ||
                      (r['date']?.toString().toLowerCase().contains(q) ?? false);
                }).map((item) {
                  final row = Map<String, dynamic>.from(item as Map);
                  final isRent = row['entryType'] == 'rent';
                  final rowId = (row['id'] ?? row['_id'] ?? '').toString();
                  final amtLabel = isRent ? '₹${row['debit']}' : '₹${row['credit']}';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            isRent ? Icons.arrow_upward : Icons.arrow_downward,
                            color: isRent ? AppColors.danger : AppColors.success,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(row['description']?.toString() ?? '',
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text('${row['date']} • बैलेंस: ₹${row['runningBalance']}',
                                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                              ],
                            ),
                          ),
                          Text(
                            isRent ? '+₹${row['debit']}' : '-₹${row['credit']}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: isRent ? AppColors.danger : AppColors.success,
                            ),
                          ),
                          if (!isRent && rowId.isNotEmpty)
                            IconButton(
                              tooltip: 'रसीद सुधारें',
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.only(left: 6),
                              icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.darkNavy),
                              onPressed: () async {
                                final meta = Map<String, dynamic>.from((row['meta'] as Map?) ?? {});
                                final amtCtrl = TextEditingController(text: '${row['credit'] ?? ''}');
                                final dateCtrl = TextEditingController(text: '${row['date'] ?? ''}');
                                final narrCtrl = TextEditingController(text: '${meta['narration'] ?? meta['notes'] ?? ''}');
                                String mode = (meta['paymentMode']?.toString() ?? 'cash');
                                final saved = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => StatefulBuilder(
                                    builder: (ctx, setD) => AlertDialog(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                      title: const Text('✏️ रसीद सुधारें', style: TextStyle(fontWeight: FontWeight.w900)),
                                      content: SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            TextField(
                                              controller: amtCtrl,
                                              keyboardType: TextInputType.number,
                                              decoration: const InputDecoration(labelText: 'सही राशि (₹) *'),
                                            ),
                                            const SizedBox(height: 8),
                                            DropdownButtonFormField<String>(
                                              value: mode,
                                              decoration: const InputDecoration(labelText: 'भुगतान माध्यम'),
                                              items: const [
                                                DropdownMenuItem(value: 'cash', child: Text('नकद (Cash)')),
                                                DropdownMenuItem(value: 'upi', child: Text('UPI / ऑनलाइन')),
                                                DropdownMenuItem(value: 'bank', child: Text('बैंक')),
                                              ],
                                              onChanged: (v) => setD(() => mode = v ?? 'cash'),
                                            ),
                                            const SizedBox(height: 8),
                                            TextField(
                                              controller: dateCtrl,
                                              decoration: const InputDecoration(labelText: 'तारीख़ (YYYY-MM-DD)'),
                                            ),
                                            const SizedBox(height: 8),
                                            TextField(
                                              controller: narrCtrl,
                                              decoration: const InputDecoration(labelText: 'विवरण / नोट'),
                                            ),
                                          ],
                                        ),
                                      ),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
                                        ElevatedButton(
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text('अपडेट करें ✓'),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                                if (saved == true) {
                                  final newAmt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                                  if (newAmt <= 0) return;
                                  try {
                                    await ApiClient.put('/parties/${_party.id}/payments/$rowId', body: {
                                      'amount': newAmt,
                                      'paymentMode': mode,
                                      'date': dateCtrl.text.trim(),
                                      'narration': narrCtrl.text.trim(),
                                    });
                                    await _loadLedger();
                                    if (mounted) {
                                      await context.read<AppDataProvider>().loadParties();
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('रसीद अपडेट हो गई और बकाया सही हो गया ✅'),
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
                                  }
                                }
                              },
                            ),
                          if (!isRent && rowId.isNotEmpty)
                            IconButton(
                              tooltip: 'रसीद PDF',
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.only(left: 6),
                              icon: const Icon(Icons.picture_as_pdf_outlined, size: 19, color: AppColors.darkNavy),
                              onPressed: () async {
                                final token = await StorageService.getToken() ?? '';
                                final url = '${ApiConfig.apiRoot}/parties/${_party.id}/payments/$rowId/receipt-pdf?token=$token';
                                await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                              },
                            ),
                          if (rowId.isNotEmpty)
                            IconButton(
                              tooltip: 'एंट्री हटाएं (बैकअप)',
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.only(left: 6),
                              icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                              onPressed: () => deleteWithBackup(
                                context,
                                apiPath: isRent
                                    ? '/rent/$rowId'
                                    : '/parties/${_party.id}/payments/$rowId',
                                entityType: isRent ? 'rent' : 'payment',
                                originalId: rowId,
                                label: '${row['description'] ?? (isRent ? 'किराया' : 'पेमेंट')} ($amtLabel)',
                                onSuccess: () async {
                                  await _loadLedger();
                                  if (mounted) {
                                    await context.read<AppDataProvider>().loadParties();
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }

  Future<void> _openPartyBatchPrintSheet() async {
    final selectedIds = _printableTimers
        .map((t) => t['id']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet();

    Future<void> launchBatch(String layout) async {
      if (selectedIds.isEmpty) return;
      final token = await StorageService.getToken() ?? '';
      final url =
          '${ApiConfig.apiRoot}/timers/batch-bill-pdf?ids=${selectedIds.join(',')}&layout=$layout&token=${Uri.encodeComponent(token)}';
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.92,
            builder: (_, scrollCtrl) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('🖨️ ${_party.name} — बिल चुनकर प्रिंट करें',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                      ),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                    ],
                  ),
                  Row(
                    children: [
                      Text('चुने गए बिल: ${selectedIds.length} / ${_printableTimers.length}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setS(() {
                          final allIds = _printableTimers
                              .map((t) => t['id']?.toString() ?? '')
                              .where((s) => s.isNotEmpty)
                              .toList();
                          if (allIds.every(selectedIds.contains)) {
                            selectedIds.clear();
                          } else {
                            selectedIds.addAll(allIds);
                          }
                        }),
                        child: const Text('सभी चुनें / हटाएं', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                      ),
                    ],
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollCtrl,
                      itemCount: _printableTimers.length,
                      itemBuilder: (_, i) {
                        final t = _printableTimers[i];
                        final tid = t['id']?.toString() ?? '';
                        final checked = selectedIds.contains(tid);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          activeColor: AppColors.darkNavy,
                          title: Text(
                            '${t['date']} • ${t['vehicleName']}${t['billCode'] != null && t['billCode'].toString().isNotEmpty ? ' (#${t['billCode']})' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                          subtitle: Text('कुल बिल: ₹${t['totalAmount']} • जमा: ₹${t['paidAmount']}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          onChanged: (v) => setS(() {
                            if (v == true) {
                              selectedIds.add(tid);
                            } else {
                              selectedIds.remove(tid);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('📄 हर बिल अलग पेज पर (1 बिल / A5)',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                      onPressed: selectedIds.isEmpty
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              launchBatch('1up');
                            },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.darkNavy,
                            minimumSize: const Size(0, 46),
                          ),
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('2 बिल / A4', style: TextStyle(fontWeight: FontWeight.w900)),
                          onPressed: selectedIds.isEmpty
                              ? null
                              : () {
                                  Navigator.pop(ctx);
                                  launchBatch('2up');
                                },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.darkNavy,
                            foregroundColor: AppColors.primary,
                            minimumSize: const Size(0, 46),
                          ),
                          icon: const Icon(Icons.grid_view_rounded, size: 18),
                          label: const Text('4 बिल / A4', style: TextStyle(fontWeight: FontWeight.w900)),
                          onPressed: selectedIds.isEmpty
                              ? null
                              : () {
                                  Navigator.pop(ctx);
                                  launchBatch('4up');
                                },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
