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
      _party = PartyModel.fromJson(Map<String, dynamic>.from(res['party'] as Map));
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
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
                        icon: const Icon(Icons.picture_as_pdf, color: AppColors.danger),
                        label: const Text('खाता-बही स्टेटमेंट PDF डाउनलोड'),
                        onPressed: () async {
                          final token = await StorageService.getToken() ?? '';
                          final url = '${ApiConfig.apiRoot}/parties/${_party.id}/statement-pdf?token=$token';
                          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                        },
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
