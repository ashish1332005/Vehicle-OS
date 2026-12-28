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
import '../../../models/party_model.dart';
import 'party_form_screen.dart';

class PartyDetailScreen extends StatefulWidget {
  final PartyModel party;
  const PartyDetailScreen({super.key, required this.party});

  @override
  State<PartyDetailScreen> createState() => _PartyDetailScreenState();
}

class _PartyDetailScreenState extends State<PartyDetailScreen> {
  List<dynamic> _timeline = [];
  late PartyModel _party;
  String? _followUpDate;
  String? _followUpNote;
  bool _loading = true;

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
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _receivePayment() async {
    final amountCtrl = TextEditingController();
    String mode = 'upi';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('पेमेंट जमा करें (Receive Payment)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'राशि (₹)'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: mode,
                decoration: const InputDecoration(labelText: 'माध्यम'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                ],
                onChanged: (v) => setD(() => mode = v ?? 'upi'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('जमा करें'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && (double.tryParse(amountCtrl.text) ?? 0) > 0) {
      await ApiClient.post('/parties/${_party.id}/payments', body: {
        'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'amount': double.parse(amountCtrl.text),
        'paymentMode': mode,
      });
      await _loadLedger();
      await context.read<AppDataProvider>().loadParties();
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
    final initial = _followUpDate != null ? (DateTime.tryParse(_followUpDate!) ?? now) : now.add(const Duration(days: 3));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now.subtract(const Duration(days: 1)),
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
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              icon: const Icon(Icons.payments),
                              label: const Text('पेमेंट लें'),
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
                const Text('खाता-बही (Ledger Timeline)',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ..._timeline.map((item) {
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
}
