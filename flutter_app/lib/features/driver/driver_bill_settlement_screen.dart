import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/api_config.dart';
import '../../core/providers/app_data_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/services/api_client.dart';
import '../../core/services/offline_sync_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/voice_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/timer_model.dart';

/// Post-STOP Complete Bill + Optional Discount + Dynamic Owner PhonePe/UPI QR +
/// Cash / Online / Partial / Udhaar Settlement + WhatsApp & Yellow JCB PDF Share.
class DriverBillSettlementScreen extends StatefulWidget {
  final String timerId;
  final TimerModel? initialTimer;
  final Map<String, dynamic>? initialBillPreview;

  const DriverBillSettlementScreen({
    super.key,
    required this.timerId,
    this.initialTimer,
    this.initialBillPreview,
  });

  @override
  State<DriverBillSettlementScreen> createState() => _DriverBillSettlementScreenState();
}

class _DriverBillSettlementScreenState extends State<DriverBillSettlementScreen> {
  TimerModel? _timer;
  String _businessName = 'Shree Ganesh Earthmovers';
  String _upiId = '';
  String _upiName = '';
  String _whatsappUrl = '';
  String _paymentStatus = 'paid_cash'; // paid_cash | paid_online | partial | due
  String _partialMode = 'cash'; // cash | upi
  bool _loadingPreview = false;
  bool _submitting = false;
  bool _settled = false;
  bool _userTouchedPayment = false;
  String? _listeningField; // 'name' | 'village' | 'mobile'
  String? _selectedPartyId;

  Future<void> _listenForField(String field, TextEditingController ctrl, {bool digitsOnly = false}) async {
    final lang = context.read<AuthProvider>().language;
    if (_listeningField == field) {
      await VoiceService.stopListening();
      if (mounted) setState(() => _listeningField = null);
      return;
    }
    setState(() => _listeningField = field);
    await VoiceService.listenOnce(
      language: lang,
      onResult: (text) {
        final cleaned = digitsOnly ? text.replaceAll(RegExp(r'[^0-9]'), '') : text.trim();
        if (cleaned.isNotEmpty) {
          ctrl.text = digitsOnly && cleaned.length > 10 ? cleaned.substring(0, 10) : cleaned;
        }
        if (mounted) setState(() => _listeningField = null);
      },
      onError: (_) {
        if (mounted) setState(() => _listeningField = null);
      },
    );
  }
  double? _settledPaidAmount;
  double? _settledDueAmount;

  final _custNameCtrl = TextEditingController();
  final _custMobileCtrl = TextEditingController();
  final _custVillageCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _discountReasonCtrl = TextEditingController();
  final _partialCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _timer = widget.initialTimer;
    _hydrateCustomerFields(_timer);
    final preview = widget.initialBillPreview;
    if (preview != null) {
      _businessName = preview['businessName']?.toString() ?? _businessName;
      _upiId = preview['upiId']?.toString() ?? '';
      _upiName = preview['upiName']?.toString() ?? _businessName;
    }
    if (_timer != null) {
      _checkAlreadySettled(_timer!);
    }
    _discountCtrl.addListener(_onValueChanged);
    _partialCtrl.addListener(_onValueChanged);
    _custNameCtrl.addListener(_onValueChanged);
    _loadCachedBusinessInfo();
    if (!widget.timerId.startsWith('offline_')) {
      _fetchBillPreview();
    }
  }

  Future<void> _loadCachedBusinessInfo() async {
    final cached = await StorageService.getBusinessCache();
    if (!mounted) return;
    setState(() {
      if (cached['businessName']?.isNotEmpty == true) _businessName = cached['businessName']!;
      if (_upiId.isEmpty && cached['upiId']?.isNotEmpty == true) _upiId = cached['upiId']!;
      if (_upiName.isEmpty && cached['upiName']?.isNotEmpty == true) _upiName = cached['upiName']!;
    });
  }

  void _onValueChanged() {
    if (mounted) setState(() {});
  }

  void _hydrateCustomerFields(TimerModel? t) {
    if (t == null) return;
    if (_custNameCtrl.text.trim().isEmpty) {
      _custNameCtrl.text = (t.customerName?.isNotEmpty == true ? t.customerName : t.partyName) ?? '';
    }
    if (_custMobileCtrl.text.trim().isEmpty) {
      _custMobileCtrl.text = (t.customerMobile?.isNotEmpty == true ? t.customerMobile : t.partyMobile) ?? '';
    }
    if (_custVillageCtrl.text.trim().isEmpty) {
      _custVillageCtrl.text = t.customerVillage ?? '';
    }
    if (t.discountAmount > 0 && (_discountCtrl.text.trim().isEmpty || _discountCtrl.text.trim() == '0')) {
      _discountCtrl.text = t.discountAmount.toStringAsFixed(0);
    }
  }

  void _checkAlreadySettled(TimerModel t) {
    if (t.paymentStatus == 'paid_cash' || t.paymentStatus == 'paid_online') {
      _settled = true;
      _paymentStatus = t.paymentStatus;
      _settledPaidAmount = t.paidAmount;
      _settledDueAmount = 0;
    } else if (t.paymentStatus == 'partial') {
      _paymentStatus = 'partial';
      _partialCtrl.text = t.paidAmount > 0 ? t.paidAmount.toStringAsFixed(0) : '';
      _partialMode = t.paidMode == 'upi' ? 'upi' : 'cash';
    } else if (t.paymentStatus == 'due') {
      _paymentStatus = 'due';
    }
  }

  @override
  void dispose() {
    _discountCtrl.removeListener(_onValueChanged);
    _partialCtrl.removeListener(_onValueChanged);
    _custNameCtrl.removeListener(_onValueChanged);
    _custNameCtrl.dispose();
    _custMobileCtrl.dispose();
    _custVillageCtrl.dispose();
    _discountCtrl.dispose();
    _discountReasonCtrl.dispose();
    _partialCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchBillPreview() async {
    setState(() => _loadingPreview = true);
    try {
      final res = await ApiClient.get('/timers/${widget.timerId}/bill-preview');
      final tMap = res['timer'] as Map?;
      if (tMap != null) {
        _timer = TimerModel.fromJson(Map<String, dynamic>.from(tMap));
        _hydrateCustomerFields(_timer);
        if (!_userTouchedPayment) {
          _checkAlreadySettled(_timer!);
        }
      }
      _businessName = res['businessName']?.toString() ?? _businessName;
      _upiId = res['upiId']?.toString() ?? _upiId;
      _upiName = res['upiName']?.toString() ?? _upiName;
      _whatsappUrl = res['whatsappUrl']?.toString() ?? _whatsappUrl;
      await StorageService.saveBusinessCache({
        'businessName': _businessName,
        'upiId': _upiId,
        'upiName': _upiName,
      });
    } catch (_) {}
    // Fallback: if bill-preview failed or timer is offline, fetch /settings directly so Owner UPI QR NEVER says missing!
    if (_upiId.isEmpty) {
      try {
        final sRes = await ApiClient.get('/settings');
        final sData = (sRes['data'] as Map?) ?? {};
        final uId = sData['upi_id']?.toString().trim() ?? '';
        final uName = sData['upi_name']?.toString().trim() ?? '';
        final bName = sData['business_name']?.toString().trim() ?? '';
        if (uId.isNotEmpty) {
          _upiId = uId;
          if (uName.isNotEmpty) _upiName = uName;
          if (bName.isNotEmpty) _businessName = bName;
          await StorageService.saveBusinessCache({
            'businessName': _businessName,
            'upiId': _upiId,
            'upiName': _upiName,
          });
        }
      } catch (_) {}
    }
    if (mounted) setState(() => _loadingPreview = false);
  }

  int get _workMinutes {
    final t = _timer;
    if (t == null) return 0;
    return t.totalWorkMinutes > 0 ? t.totalWorkMinutes : (t.durationMinutes ?? 0);
  }

  bool get _isTrip => _timer?.billingMode == 'per_trip';

  double get _effectiveMaxRate {
    final t = _timer;
    if (t == null) return 0;
    final m = t.maxRate ?? 0;
    return m > 0 ? m : t.rate;
  }

  double get _effectiveRate {
    final t = _timer;
    if (t == null) return 0;
    return t.rate > 0 ? t.rate : _effectiveMaxRate;
  }

  double get _grossAmount {
    final t = _timer;
    if (t == null) return 0;
    if (_isTrip) return (t.tripsCount * _effectiveMaxRate).roundToDouble();
    return ((_workMinutes * _effectiveMaxRate) / 60).roundToDouble();
  }

  double get _rateBasedAmount {
    final t = _timer;
    if (t == null) return 0;
    if (_isTrip) return (t.tripsCount * _effectiveRate).roundToDouble();
    return ((_workMinutes * _effectiveRate) / 60).roundToDouble();
  }

  double get _flatDiscount {
    final d = double.tryParse(_discountCtrl.text.trim()) ?? 0;
    return d < 0 ? 0 : d;
  }

  double get _finalAmount {
    final f = _rateBasedAmount - _flatDiscount;
    return (f < 0 ? 0 : f).roundToDouble();
  }

  double get _totalDiscount {
    // Only true flat money discount counts as discount — negotiated rate (maxRate vs rate) is NOT a discount!
    return _flatDiscount.roundToDouble();
  }

  double get _effectivePaid {
    if (_paymentStatus == 'paid_cash' || _paymentStatus == 'paid_online') {
      return _finalAmount;
    }
    if (_paymentStatus == 'due') return 0;
    final p = double.tryParse(_partialCtrl.text.trim()) ?? 0;
    return p.clamp(0, _finalAmount).toDouble();
  }

  double get _dueAmount {
    final rem = _finalAmount - _effectivePaid;
    return rem < 0 ? 0 : rem;
  }

  String? _buildDynamicUpiLink(double amount) {
    final id = _upiId.trim();
    if (id.isEmpty) return null;
    final params = <String, String>{
      'pa': id,
      'pn': _upiName.trim().isNotEmpty ? _upiName.trim() : _businessName,
      'cu': 'INR',
      if (amount > 0) 'am': amount.toStringAsFixed(0),
      'tn': 'Bill #${_timer?.serialNo ?? ''} ${_custNameCtrl.text.trim()}'.trim(),
    };
    return Uri(scheme: 'upi', host: 'pay', queryParameters: params).toString();
  }

  String _formatIstTime(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '-';
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('hh:mm a').format(ist);
  }

  String _buildFallbackWhatsAppUrl() {
    final t = _timer;
    final duration = _isTrip
        ? '${t?.tripsCount ?? 1} फेरे / ट्रिप'
        : '${_workMinutes ~/ 60} घं ${_workMinutes % 60} मि';
    final statusLabel = _paymentStatus == 'paid_cash'
        ? 'नकद जमा ✅'
        : _paymentStatus == 'paid_online'
            ? 'ऑनलाइन जमा (UPI) ✅'
            : _paymentStatus == 'partial'
                ? 'आंशिक जमा (₹${(_settledPaidAmount ?? _effectivePaid).toStringAsFixed(0)} मिला, ₹${(_settledDueAmount ?? _dueAmount).toStringAsFixed(0)} बाकी)'
                : 'उधार / बाकी';
    final msg = [
      '*$_businessName*',
      'बिल क्रमांक: #${t?.serialNo ?? '-'}',
      'गाड़ी: ${t?.vehicleName ?? 'JCB'}',
      'ग्राहक: ${_custNameCtrl.text.trim().isNotEmpty ? _custNameCtrl.text.trim() : 'ग्राहक'}',
      'काम: $duration',
      if (_totalDiscount > 0) 'कुल राशि: ₹${_grossAmount.toStringAsFixed(0)}\nछूट: -₹${_totalDiscount.toStringAsFixed(0)}',
      '*अंतिम बिल: ₹${_finalAmount.toStringAsFixed(0)}*',
      'स्थिति: $statusLabel',
    ].join('\n');
    final digits = _custMobileCtrl.text.replaceAll(RegExp(r'\D'), '');
    final phone = digits.length == 10 ? '91$digits' : (digits.length >= 11 ? digits : '');
    final encoded = Uri.encodeComponent(msg);
    return phone.isNotEmpty ? 'https://wa.me/$phone?text=$encoded' : 'https://wa.me/?text=$encoded';
  }

  Future<void> _submitSettlement() async {
    if (_submitting) return;
    if (_paymentStatus == 'partial' && (_effectivePaid <= 0 || _effectivePaid >= _finalAmount)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('आंशिक भुगतान में मिली राशि 0 से ज़्यादा और कुल बिल से कम होनी चाहिए।'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    if (widget.timerId.startsWith('offline_')) {
      await _saveOfflineSettlement();
      if (mounted) setState(() => _submitting = false);
      return;
    }
    try {
      final res = await ApiClient.post('/timers/${widget.timerId}/settle', body: {
        'discountAmount': _flatDiscount,
        if (_discountReasonCtrl.text.trim().isNotEmpty) 'discountReason': _discountReasonCtrl.text.trim(),
        'paymentStatus': _paymentStatus,
        'paidAmount': _effectivePaid,
        if (_paymentStatus == 'partial') 'paymentMode': _partialMode,
        if (_selectedPartyId != null) 'partyId': _selectedPartyId,
        if (_custNameCtrl.text.trim().isNotEmpty) 'customerName': _custNameCtrl.text.trim(),
        if (_custMobileCtrl.text.trim().isNotEmpty) 'customerMobile': _custMobileCtrl.text.trim(),
        if (_custVillageCtrl.text.trim().isNotEmpty) 'customerVillage': _custVillageCtrl.text.trim(),
      });

      final tMap = res['data'] as Map?;
      if (tMap != null) {
        _timer = TimerModel.fromJson(Map<String, dynamic>.from(tMap));
      }
      final summary = res['summary'] as Map?;
      _settledPaidAmount = (summary?['effectivePaid'] as num?)?.toDouble() ?? _effectivePaid;
      _settledDueAmount = (summary?['dueAmount'] as num?)?.toDouble() ?? _dueAmount;
      _whatsappUrl = res['whatsappUrl']?.toString() ?? _whatsappUrl;
      _upiId = res['upiId']?.toString() ?? _upiId;
      _upiName = res['upiName']?.toString() ?? _upiName;
      _settled = true;

      if (mounted) {
        await context.read<AppDataProvider>().loadForDriver();
        final lang = context.read<AuthProvider>().language;
        await VoiceService.speak('बिल और भुगतान सफलतापूर्वक सेव हो गया है।', language: lang);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('बिल और पेमेंट सेव हो गया ✅'),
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
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _saveOfflineSettlement() async {
    final queue = await StorageService.getOfflineQueue();
    final list = List<dynamic>.from(queue['timerSessions'] as List<dynamic>? ?? []);
    final clientId = widget.timerId.replaceFirst('offline_', '');
    final settledMode = _paymentStatus == 'paid_online'
        ? 'upi'
        : (_paymentStatus == 'paid_cash' ? 'cash' : (_paymentStatus == 'partial' ? _partialMode : null));
    bool updated = false;
    for (int i = 0; i < list.length; i++) {
      final item = Map<String, dynamic>.from(list[i] as Map);
      if (item['clientId'] == clientId || item['id'] == widget.timerId) {
        item['discountAmount'] = _flatDiscount;
        item['paymentStatus'] = _paymentStatus;
        item['paidAmount'] = _effectivePaid;
        item['paidMode'] = settledMode;
        item['settledAt'] = DateTime.now().toIso8601String();
        if (_custNameCtrl.text.trim().isNotEmpty) item['customerName'] = _custNameCtrl.text.trim();
        if (_custMobileCtrl.text.trim().isNotEmpty) item['customerMobile'] = _custMobileCtrl.text.trim();
        if (_custVillageCtrl.text.trim().isNotEmpty) item['customerVillage'] = _custVillageCtrl.text.trim();
        if (_discountReasonCtrl.text.trim().isNotEmpty) item['notes'] = _discountReasonCtrl.text.trim();
        list[i] = item;
        updated = true;
        break;
      }
    }
    if (!updated && _timer != null) {
      final raw = _timer!.toJson();
      raw['clientId'] = clientId;
      raw['discountAmount'] = _flatDiscount;
      raw['paymentStatus'] = _paymentStatus;
      raw['paidAmount'] = _effectivePaid;
      raw['paidMode'] = settledMode;
      raw['settledAt'] = DateTime.now().toIso8601String();
      list.add(raw);
    }
    queue['timerSessions'] = list;
    await StorageService.saveOfflineQueue(queue);
    await OfflineSyncService.syncNow();
    if (mounted) {
      setState(() {
        _settledPaidAmount = _effectivePaid;
        _settledDueAmount = _dueAmount;
        _settled = true;
      });
      final lang = context.read<AuthProvider>().language;
      await VoiceService.speak('ऑफलाइन बिल सेव हो गया है। नेटवर्क आते ही सर्वर पर अपडेट हो जाएगा।', language: lang);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ऑफलाइन बिल सेव हो गया — नेट आते ही असली समय के साथ सिंक होगा ✅'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _openWhatsApp() async {
    final target = _whatsappUrl.trim().isNotEmpty ? _whatsappUrl.trim() : _buildFallbackWhatsAppUrl();
    final ok = await launchUrl(Uri.parse(target), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp नहीं खुल पाया।'), backgroundColor: AppColors.danger),
      );
    }
  }

  Future<void> _openPdf() async {
    if (widget.timerId.startsWith('offline_')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ऑफलाइन बिल का PDF नेट आने और सिंक होने के बाद खुलेगा ⏳'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
      return;
    }
    final token = await StorageService.getToken();
    final url =
        '${ApiConfig.apiRoot}/timers/${widget.timerId}/jcb-bill-pdf?token=${Uri.encodeComponent(token ?? '')}';
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF नहीं खुल पाया।'), backgroundColor: AppColors.danger),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _timer;
    final serial = (t?.billCode?.isNotEmpty == true)
        ? '#${t!.billCode}'
        : (t?.serialNo != null ? '#${t!.serialNo}' : '');
    final showQrBox = !_settled &&
        (_paymentStatus == 'paid_online' || (_paymentStatus == 'partial' && _partialMode == 'upi'));
    final qrAmount = _paymentStatus == 'paid_online' ? _finalAmount : _effectivePaid;
    final upiLink = _buildDynamicUpiLink(qrAmount);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.darkNavy,
        title: Text(
          'काम का बिल $serial'.trim(),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          IconButton(
            tooltip: 'सुनें',
            icon: const Icon(Icons.volume_up_rounded),
            onPressed: () {
              final lang = context.read<AuthProvider>().language;
              final txt = _settled
                  ? 'बिल सेव हो गया है। व्हाट्सऐप या पीडीएफ बटन से ग्राहक को बिल भेजें।'
                  : 'ग्राहक का कुल बिल ${_finalAmount.toStringAsFixed(0)} रुपये है। भुगतान का तरीका चुनकर सेव करें।';
              VoiceService.speak(txt, language: lang);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (_loadingPreview) const LinearProgressIndicator(minHeight: 3),

            // 1. Yellow JCB Bill Summary Card
            Container(
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primaryDark, width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    color: AppColors.darkNavy,
                    child: Row(
                      children: [
                        const Icon(Icons.receipt_long, color: AppColors.primary, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${t?.vehicleName ?? 'JCB'}${t?.registrationNo != null && t!.registrationNo!.isNotEmpty ? ' (${t.registrationNo})' : ''}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (_settled)
                          StatusBadge.success('जमा ✓')
                        else
                          StatusBadge.warning('बिल तैयार'),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        _billRow('समय', '${_formatIstTime(t?.startTime)}  →  ${_formatIstTime(t?.endTime)}'),
                        const SizedBox(height: 6),
                        _billRow(
                          _isTrip ? 'फेरे / ट्रिप' : 'कुल काम समय',
                          _isTrip
                              ? '${t?.tripsCount ?? 1} फेरे'
                              : '${_workMinutes ~/ 60} घं ${_workMinutes % 60} मि',
                        ),
                        if ((t?.totalBreakMinutes ?? 0) > 0) ...[
                          const SizedBox(height: 4),
                          _billRow('ब्रेक (बिल में नहीं)', '${t!.totalBreakMinutes} मिनट',
                              valueColor: AppColors.warning),
                        ],
                        const SizedBox(height: 6),
                        _billRow(
                          'रेट',
                          '₹${_effectiveRate.toStringAsFixed(0)}${_isTrip ? '/फेरा' : '/घंटा'}',
                        ),
                        if (_totalDiscount > 0) ...[
                          const SizedBox(height: 6),
                          _billRow('कुल राशि', '₹${_grossAmount.toStringAsFixed(0)}'),
                          const SizedBox(height: 4),
                          _billRow('छूट (Discount)', '- ₹${_totalDiscount.toStringAsFixed(0)}',
                              valueColor: AppColors.danger),
                        ],
                        const Divider(color: AppColors.primaryDark, height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'अंतिम बिल राशि',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: AppColors.darkNavy,
                              ),
                            ),
                            Text(
                              '₹${_finalAmount.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                color: AppColors.darkNavy,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 2. Customer Details Card (Village Dropdown -> Party Dropdown -> Name+Mic -> 10-Digit Mobile+Mic)
            if (!_settled) ...[
              Builder(builder: (_) {
                final allParties = context.watch<AppDataProvider>().parties;
                final villages = allParties
                    .map((p) => (p.village ?? '').trim())
                    .where((v) => v.isNotEmpty)
                    .toSet()
                    .toList()
                  ..sort();
                final curVillage = _custVillageCtrl.text.trim();
                final villageDropdownVal = villages.contains(curVillage) ? curVillage : '__NEW__';
                final villageParties = curVillage.isEmpty
                    ? allParties
                    : allParties.where((p) => (p.village ?? '').trim() == curVillage).toList();
                final mobDigits = _custMobileCtrl.text.replaceAll(RegExp(r'[^0-9]'), '').length;

                return AppCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ग्राहक विवरण (बोलकर या चुनकर भरें)',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 10),
                      // 1. Village Dropdown
                      if (villages.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          value: villageDropdownVal,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: '1. गाँव चुनें (Dropdown)',
                            prefixIcon: Icon(Icons.location_city_outlined),
                          ),
                          items: [
                            ...villages.map((v) => DropdownMenuItem(value: v, child: Text('📍 $v'))),
                            const DropdownMenuItem(value: '__NEW__', child: Text('➕ नया गाँव लिखें / बोलें')),
                          ],
                          onChanged: (v) {
                            setState(() {
                              if (v != null && v != '__NEW__') {
                                _custVillageCtrl.text = v;
                              } else if (v == '__NEW__' && villages.contains(_custVillageCtrl.text.trim())) {
                                _custVillageCtrl.clear();
                              }
                              _selectedPartyId = null;
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                      // New/Custom Village input with Mic
                      if (villageDropdownVal == '__NEW__' || villages.isEmpty) ...[
                        TextField(
                          controller: _custVillageCtrl,
                          decoration: InputDecoration(
                            labelText: 'गाँव का नाम (बोलकर या लिखें)',
                            prefixIcon: const Icon(Icons.location_on_outlined),
                            suffixIcon: IconButton(
                              tooltip: 'बोलकर गाँव भरें',
                              icon: Icon(
                                _listeningField == 'village' ? Icons.mic : Icons.mic_none,
                                color: _listeningField == 'village' ? AppColors.danger : AppColors.primaryDark,
                              ),
                              onPressed: () => _listenForField('village', _custVillageCtrl),
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
                      ],
                      // 2. Existing Customer Dropdown (auto-fills Name + Village + Mobile!)
                      if (villageParties.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          value: villageParties.any((p) => p.id == _selectedPartyId) ? _selectedPartyId : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: '2. पुराना ग्राहक चुनें (ऑटो-भर जाएगा)',
                            prefixIcon: Icon(Icons.people_outline),
                          ),
                          items: [
                            const DropdownMenuItem<String>(value: null, child: Text('➕ नया ग्राहक नीचे लिखें/बोलें')),
                            ...villageParties.map((p) => DropdownMenuItem<String>(
                                  value: p.id,
                                  child: Text(
                                    '${p.name}${p.village != null && p.village!.isNotEmpty ? ' (${p.village})' : ''}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )),
                          ],
                          onChanged: (pid) {
                            setState(() {
                              _selectedPartyId = pid;
                              if (pid != null) {
                                final match = villageParties.firstWhere((p) => p.id == pid);
                                _custNameCtrl.text = match.name;
                                if (match.village != null && match.village!.isNotEmpty) {
                                  _custVillageCtrl.text = match.village!;
                                }
                                if (match.mobile != null && match.mobile!.isNotEmpty) {
                                  _custMobileCtrl.text = match.mobile!;
                                }
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                      // 3. Customer Name with Mic button right next to it!
                      TextField(
                        controller: _custNameCtrl,
                        decoration: InputDecoration(
                          labelText: 'ग्राहक का नाम (बोलकर या लिखें)',
                          prefixIcon: const Icon(Icons.person_outline),
                          suffixIcon: IconButton(
                            tooltip: 'बोलकर नाम भरें',
                            icon: Icon(
                              _listeningField == 'name' ? Icons.mic : Icons.mic_none,
                              color: _listeningField == 'name' ? AppColors.danger : AppColors.primaryDark,
                            ),
                            onPressed: () => _listenForField('name', _custNameCtrl),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // 4. Easy 10-Digit Mobile Number with Mic + Live 10-digit Badge
                      TextField(
                        controller: _custMobileCtrl,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                        decoration: InputDecoration(
                          labelText: 'मोबाइल नंबर (10 अंक)',
                          hintText: '98XXXXXXXX',
                          prefixIcon: const Icon(Icons.phone_outlined),
                          helperText: mobDigits == 10
                              ? '✅ 10 अंक पूरे हो गए'
                              : (mobDigits > 0 ? '$mobDigits / 10 अंक' : 'माइक दबाकर बोलें या टाइप करें'),
                          helperStyle: TextStyle(
                            color: mobDigits == 10 ? AppColors.success : AppColors.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                          suffixIcon: IconButton(
                            tooltip: 'बोलकर मोबाइल नंबर भरें',
                            icon: Icon(
                              _listeningField == 'mobile' ? Icons.mic : Icons.mic_none,
                              color: _listeningField == 'mobile' ? AppColors.danger : AppColors.primaryDark,
                            ),
                            onPressed: () => _listenForField('mobile', _custMobileCtrl, digitsOnly: true),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),

              // 3. Optional Discount Card
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('छूट दें (Discount — वैकल्पिक)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [0, 50, 100, 200, 500].map((amt) {
                        final selected = _flatDiscount.round() == amt;
                        return ChoiceChip(
                          label: Text(
                            amt == 0 ? '₹0' : '₹$amt',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: selected ? Colors.white : AppColors.darkNavy,
                            ),
                          ),
                          selected: selected,
                          selectedColor: AppColors.darkNavy,
                          backgroundColor: AppColors.primaryLight,
                          onSelected: (_) => _discountCtrl.text = '$amt',
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _discountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'छूट राशि (₹)',
                              prefixIcon: Icon(Icons.local_offer_outlined),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _discountReasonCtrl,
                            decoration: const InputDecoration(
                              labelText: 'कारण (optional)',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 4. 4 Giant Payment Mode Cards (2x2 Grid)
              const Text(
                'भुगतान का तरीका चुनें',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 2.0,
                children: [
                  _modeTile('paid_cash', '💵 नकद (Cash)', 'पूरा नकद मिला', Icons.payments_outlined, AppColors.success),
                  _modeTile('paid_online', '📱 ऑनलाइन QR', 'PhonePe / UPI', Icons.qr_code_2, AppColors.darkNavy),
                  _modeTile('partial', '⚡ आधा मिला', 'कुछ अभी / कुछ बाकी', Icons.pie_chart_outline, AppColors.warning),
                  _modeTile('due', '⏳ उधार (बाकी)', 'बाद में मिलेगा', Icons.schedule, AppColors.danger),
                ],
              ),

              if (_paymentStatus == 'partial') ...[
                const SizedBox(height: 12),
                AppCard(
                  color: AppColors.warningLight,
                  borderColor: AppColors.warning,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _partialCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                        decoration: const InputDecoration(
                          labelText: 'अभी कितने रुपये मिले (₹)',
                          prefixIcon: Icon(Icons.currency_rupee),
                          fillColor: Colors.white,
                          filled: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('💵 नकद मिला', style: TextStyle(fontWeight: FontWeight.w800))),
                              selected: _partialMode == 'cash',
                              selectedColor: AppColors.success,
                              labelStyle: TextStyle(color: _partialMode == 'cash' ? Colors.white : AppColors.darkNavy),
                              onSelected: (_) => setState(() => _partialMode = 'cash'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('📱 ऑनलाइन UPI', style: TextStyle(fontWeight: FontWeight.w800))),
                              selected: _partialMode == 'upi',
                              selectedColor: AppColors.darkNavy,
                              labelStyle: TextStyle(color: _partialMode == 'upi' ? Colors.white : AppColors.darkNavy),
                              onSelected: (_) => setState(() => _partialMode = 'upi'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'मिले: ₹${_effectivePaid.toStringAsFixed(0)}  •  बाकी उधार: ₹${_dueAmount.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                      ),
                    ],
                  ),
                ),
              ],

              // Dynamic Owner PhonePe / UPI QR Box
              if (showQrBox) ...[
                const SizedBox(height: 12),
                if (upiLink != null)
                  AppCard(
                    borderColor: AppColors.darkNavy,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(
                          qrAmount > 0 ? 'स्कैन कर ₹${qrAmount.toStringAsFixed(0)} भेजें' : 'स्कैन कर UPI भुगतान करें',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            'https://api.qrserver.com/v1/create-qr-code/?size=280x280&data=${Uri.encodeComponent(upiLink)}',
                            width: 220,
                            height: 220,
                            loadingBuilder: (_, child, progress) => progress == null
                                ? child
                                : const SizedBox(
                                    width: 220,
                                    height: 220,
                                    child: Center(child: CircularProgressIndicator()),
                                  ),
                            errorBuilder: (_, __, ___) => const SizedBox(
                              width: 220,
                              height: 120,
                              child: Center(
                                child: Text(
                                  'QR लोड नहीं हुआ — इंटरनेट जांचें या नीचे UPI ID पर भेजें।',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'UPI ID: $_upiId',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy, size: 18),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: _upiId));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('UPI ID कॉपी हो गया!')),
                                );
                              },
                            ),
                          ],
                        ),
                        const Text(
                          'ग्राहक को यह QR स्कैन कराएं (PhonePe / GPay / Paytm)',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  )
                else
                  const AppCard(
                    color: AppColors.warningLight,
                    borderColor: AppColors.warning,
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: AppColors.warning),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'मालिक ने सेटिंग्स में UPI ID नहीं डाला है — फिर भी ऑनलाइन भुगतान दर्ज कर सकते हैं।',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],

              const SizedBox(height: 18),
              SizedBox(
                height: 60,
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: _submitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        )
                      : const Icon(Icons.check_circle, size: 28),
                  label: Text(
                    _paymentStatus == 'due'
                        ? 'उधार बिल सेव करें (₹${_finalAmount.toStringAsFixed(0)})'
                        : 'बिल और पेमेंट सेव करें (₹${_effectivePaid.toStringAsFixed(0)})',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                  onPressed: _submitting ? null : _submitSettlement,
                ),
              ),
            ] else ...[
              // Settled Confirmation Card
              AppCard(
                color: AppColors.successLight,
                borderColor: AppColors.success,
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const Icon(Icons.check_circle, color: AppColors.success, size: 54),
                    const SizedBox(height: 6),
                    const Text(
                      'बिल और भुगतान सेव हो गया!',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.darkNavy),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'जमा: ₹${(_settledPaidAmount ?? _effectivePaid).toStringAsFixed(0)}  •  बाकी: ₹${(_settledDueAmount ?? _dueAmount).toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],

            // Share Actions (WhatsApp + Yellow JCB PDF)
            const SizedBox(height: 14),
            SizedBox(
              height: 54,
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.share, size: 24),
                label: const Text('WhatsApp पर बिल भेजें', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                onPressed: _openWhatsApp,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 54,
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.darkNavy,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.picture_as_pdf, size: 24),
                label: const Text('JCB बिल PDF खोलें / प्रिंट करें', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                onPressed: _openPdf,
              ),
            ),
            if (_settled) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 52,
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.home),
                  label: const Text('होम पर वापस जाएं', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  onPressed: () => Navigator.pop(context, true),
                ),
              ),
            ],
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _billRow(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: valueColor ?? AppColors.darkNavy,
            ),
          ),
        ),
      ],
    );
  }

  Widget _modeTile(String mode, String title, String subtitle, IconData icon, Color accent) {
    final selected = _paymentStatus == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() {
        _userTouchedPayment = true;
        _paymentStatus = mode;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? accent : AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? accent : AppColors.border, width: selected ? 2 : 1),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? Colors.white : accent, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: selected ? Colors.white : AppColors.darkNavy,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: selected ? Colors.white70 : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
