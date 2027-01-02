import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/loading_view.dart';

/// Proper Party-Style Driver Khata Book (ड्राइवर खाताबही):
/// - All-time Running Balance: Total Salary Earned (-) Total Advances/Payments = Net Payable / Excess Advance
/// - 100% Admin Control: Add backdated advance/payment (Date Picker), Edit (✏️) & Delete (🗑️ -> Trash Backup) every entry
/// - 1-Tap WhatsApp Share of Driver's Khata Statement
class DriverKhataScreen extends StatefulWidget {
  final String driverId;
  final String driverName;

  const DriverKhataScreen({
    super.key,
    required this.driverId,
    required this.driverName,
  });

  @override
  State<DriverKhataScreen> createState() => _DriverKhataScreenState();
}

class _DriverKhataScreenState extends State<DriverKhataScreen> {
  Map<String, dynamic> _driver = {};
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _timeline = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/drivers/${widget.driverId}/khata');
      _driver = Map<String, dynamic>.from((res['driver'] as Map?) ?? {});
      _summary = Map<String, dynamic>.from((res['summary'] as Map?) ?? {});
      _timeline = (res['timeline'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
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

  Future<void> _openAdvanceForm({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    String dateStr = existing?['date']?.toString() ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
    final amtCtrl = TextEditingController(
      text: isEdit ? ((existing['debit'] as num?)?.toDouble() ?? 0).toStringAsFixed(0) : '',
    );
    final notesCtrl = TextEditingController(text: existing?['notes']?.toString() ?? '');
    String payMode = existing?['paymentMode']?.toString() ?? 'cash';
    if (!const ['cash', 'upi', 'bank'].contains(payMode)) payMode = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text(
            isEdit ? '✏️ उपाड़ / भुगतान सुधारें' : '💵 उपाड़ / सैलरी भुगतान दें',
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final initDt = DateTime.tryParse(dateStr) ?? DateTime.now();
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: initDt.isAfter(DateTime.now()) ? DateTime.now() : initDt,
                      firstDate: DateTime(2023),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      setD(() => dateStr = DateFormat('yyyy-MM-dd').format(picked));
                    }
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: '📅 तारीख (बदलने के लिए टच करें)',
                      prefixIcon: Icon(Icons.calendar_today, size: 16),
                    ),
                    child: Text(dateStr, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'राशि (₹) *'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: payMode,
                  decoration: const InputDecoration(labelText: 'भुगतान माध्यम'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('नकद (Cash)')),
                    DropdownMenuItem(value: 'upi', child: Text('ऑनलाइन (UPI / PhonePe)')),
                    DropdownMenuItem(value: 'bank', child: Text('बैंक (Bank)')),
                  ],
                  onChanged: (v) => setD(() => payMode = v ?? 'cash'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'विवरण / नोट (जैसे: सैलरी पेमेंट / घर खर्च)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.darkNavy,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isEdit ? 'अपडेट करें' : 'सेव करें', style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
      if (amt <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('कृपया सही राशि (₹) दर्ज करें!'), backgroundColor: AppColors.danger),
          );
        }
        return;
      }
      try {
        if (isEdit) {
          await ApiClient.put('/drivers/${widget.driverId}/advances/${existing['id']}', body: {
            'date': dateStr,
            'amount': amt,
            'paymentMode': payMode,
            'notes': notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
          });
        } else {
          await ApiClient.post('/drivers/${widget.driverId}/advances', body: {
            'date': dateStr,
            'amount': amt,
            'paymentMode': payMode,
            if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
          });
        }
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEdit ? 'एंट्री अपडेट हो गई ✅' : 'उपाड़ / भुगतान सेव हो गया ✅'),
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
  }

  Future<void> _shareWhatsApp() async {
    final earned = (_summary['totalEarned'] as num?)?.round() ?? 0;
    final paid = (_summary['totalAdvance'] as num?)?.round() ?? 0;
    final net = (_summary['netBalance'] as num?)?.round() ?? 0;
    final recent = _timeline.take(8).map((ev) {
      final isSal = ev['entryType'] == 'salary';
      final amt = isSal ? '+₹${ev['credit']}' : '-₹${ev['debit']}';
      return '• ${ev['date']}: ${ev['description']} | $amt | शेष ₹${ev['runningBalance']}';
    }).join('\n');

    final msg = [
      '*ड्राइवर सैलरी खाताबही — ${widget.driverName}*',
      'कुल हाज़िरी: Full ${_summary['fullDays'] ?? 0}, Half ${_summary['halfDays'] ?? 0}, Absent ${_summary['absentDays'] ?? 0}',
      'कुल सैलरी कमाई: ₹$earned',
      'कुल उपाड़ / भुगतान: ₹$paid',
      net >= 0 ? '*देना बाकी: ₹$net*' : '*ज़्यादा उपाड़ लिया: ₹${net.abs()}*',
      if (recent.isNotEmpty) '\n*हालिया एंट्रियाँ:*\n$recent',
    ].join('\n');

    final digits = (_driver['mobile']?.toString() ?? '').replaceAll(RegExp(r'\D'), '');
    final phone = digits.length == 10 ? '91$digits' : (digits.length >= 11 ? digits : '');
    final url = phone.isNotEmpty
        ? 'https://wa.me/$phone?text=${Uri.encodeComponent(msg)}'
        : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _openEntryDetailSheet(Map<String, dynamic> ev) {
    final isSalary = ev['entryType'] == 'salary';
    final credit = (ev['credit'] as num?)?.round() ?? 0;
    final debit = (ev['debit'] as num?)?.round() ?? 0;
    final bal = (ev['runningBalance'] as num?)?.round() ?? 0;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isSalary ? '💰 सैलरी एंट्री (ऑटो)' : '💵 उपाड़ / भुगतान विवरण',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const Divider(height: 12),
              Text(ev['description']?.toString() ?? '-',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
              const SizedBox(height: 6),
              Text(
                '📅 तारीख: ${ev['date'] ?? '-'}${ev['paymentMode'] != null ? '  •  माध्यम: ${ev['paymentMode'].toString().toUpperCase()}' : ''}',
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
              ),
              if ((ev['notes']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('📝 नोट: ${ev['notes']}', style: const TextStyle(fontSize: 13, color: AppColors.darkNavy)),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _kpiCard(
                      isSalary ? 'कमाया (+)' : 'दिया (-)',
                      isSalary ? '+₹$credit' : '-₹$debit',
                      isSalary ? AppColors.success : AppColors.danger,
                      isSalary ? AppColors.successLight : AppColors.dangerLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _kpiCard(
                      'उस समय शेष',
                      bal >= 0 ? '₹$bal' : '-₹${bal.abs()}',
                      bal >= 0 ? AppColors.darkNavy : AppColors.danger,
                      AppColors.primaryLight,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (isSalary)
                const Text(
                  'यह सैलरी ड्राइवर की हाज़िरी से अपने-आप बनी है। इसे बदलने के लिए ड्राइवर की हाज़िरी अपडेट करें।',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.darkNavy,
                          minimumSize: const Size(0, 46),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('सुधारें (Edit)', style: TextStyle(fontWeight: FontWeight.w900)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _openAdvanceForm(existing: ev);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          side: const BorderSide(color: AppColors.danger),
                        ),
                        icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 18),
                        label: const Text('हटाएं',
                            style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w900)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          deleteWithBackup(
                            context,
                            apiPath: '/drivers/${widget.driverId}/advances/${ev['id']}',
                            entityType: 'driver_advance',
                            originalId: ev['id'].toString(),
                            label: '${widget.driverName} — उपाड़ ₹$debit (${ev['date']})',
                            onSuccess: _load,
                          );
                        },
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
    final earned = (_summary['totalEarned'] as num?)?.round() ?? 0;
    final paid = (_summary['totalAdvance'] as num?)?.round() ?? 0;
    final net = (_summary['netBalance'] as num?)?.round() ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text('📒 ${widget.driverName} — खाताबही'),
        actions: [
          IconButton(
            tooltip: 'WhatsApp शेयर',
            icon: const Icon(Icons.share, color: AppColors.darkNavy),
            onPressed: _shareWhatsApp,
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(message: 'ड्राइवर खाताबही लोड हो रही है...')
          : Column(
              children: [
                // Top Authentic KhataBook Summary Header
                Container(
                  color: AppColors.card,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.primaryDark.withOpacity(0.5)),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  net >= 0 ? 'देना बाकी (Net Payable)' : 'ज़्यादा उपाड़ दिया',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textSecondary),
                                ),
                                Text(
                                  '₹${net.abs()}',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: net >= 0 ? AppColors.darkNavy : AppColors.danger,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'कुल सैलरी: ₹$earned',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.success),
                                  ),
                                ),
                                Text(
                                  'कुल दिया (उपाड़): ₹$paid',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.danger),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'हाज़िरी: Full ${_summary['fullDays'] ?? 0} • Half ${_summary['halfDays'] ?? 0} • Absent ${_summary['absentDays'] ?? 0} • दर: ₹${_driver['salaryAmount'] ?? 0}/${_driver['salaryType'] == 'daily_rate' ? 'दिन' : 'माह'}',
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),

                // Authentic KhataBook 3-Column Sticky Table Header (ZERO horizontal overflow!)
                Container(
                  color: AppColors.darkNavy,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: const Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text('एंट्री / विवरण',
                            style: TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w900)),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('दिया (-)',
                            textAlign: TextAlign.right,
                            style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 12, fontWeight: FontWeight.w900)),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('कमाया (+)',
                            textAlign: TextAlign.right,
                            style: TextStyle(color: Color(0xFF86EFAC), fontSize: 12, fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ),
                ),

                // Scrollable KhataBook Entry Rows
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: _timeline.isEmpty
                        ? ListView(
                            padding: const EdgeInsets.all(24),
                            children: const [
                              AppCard(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Center(child: Text('अभी तक कोई सैलरी या उपाड़ एंट्री दर्ज नहीं है।')),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 20),
                            itemCount: _timeline.length,
                            separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                            itemBuilder: (_, idx) {
                              final ev = _timeline[idx];
                              final isSalary = ev['entryType'] == 'salary';
                              final credit = (ev['credit'] as num?)?.round() ?? 0;
                              final debit = (ev['debit'] as num?)?.round() ?? 0;
                              final bal = (ev['runningBalance'] as num?)?.round() ?? 0;

                              return InkWell(
                                onTap: () => _openEntryDetailSheet(ev),
                                child: Container(
                                  color: isSalary ? const Color(0xFFF7FDF9) : Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        flex: 5,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ev['description']?.toString() ?? '-',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.darkNavy,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${ev['date'] ?? '-'}${!isSalary && ev['paymentMode'] != null ? ' • ${ev['paymentMode'].toString().toUpperCase()}' : ''}',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppColors.background,
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: AppColors.border),
                                              ),
                                              child: Text(
                                                'शेष: ${bal >= 0 ? '₹$bal' : '-₹${bal.abs()}'}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: bal >= 0 ? AppColors.textSecondary : AppColors.danger,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          debit > 0 ? '₹$debit' : '',
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                            color: AppColors.danger,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          credit > 0 ? '₹$credit' : '',
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                            color: AppColors.success,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),

                // Sticky Bottom KhataBook Action Bar
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    decoration: const BoxDecoration(
                      color: AppColors.card,
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.darkNavy,
                              minimumSize: const Size(0, 48),
                            ),
                            icon: const Icon(Icons.add_circle_outline, size: 19),
                            label: const Text('उपाड़ / सैलरी दें', style: TextStyle(fontWeight: FontWeight.w900)),
                            onPressed: () => _openAdvanceForm(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              side: const BorderSide(color: AppColors.success),
                            ),
                            icon: const Icon(Icons.chat, color: AppColors.success, size: 18),
                            label: const Text('WhatsApp',
                                style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w800)),
                            onPressed: _shareWhatsApp,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _kpiCard(String label, String value, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fg.withOpacity(0.35)),
      ),
      child: Column(
        children: [
          Text(label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          FittedBox(
            child: Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: fg)),
          ),
        ],
      ),
    );
  }
}
