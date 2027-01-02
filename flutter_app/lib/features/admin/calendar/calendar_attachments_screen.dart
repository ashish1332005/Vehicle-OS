import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_view.dart';

/// Date-wise File Attachment Calendar (matches client audio request):
/// Attach any daily bill, photo, wedding card, or document to any date,
/// and view all attached files directly on that calendar date.
class CalendarAttachmentsScreen extends StatefulWidget {
  const CalendarAttachmentsScreen({super.key});

  @override
  State<CalendarAttachmentsScreen> createState() => _CalendarAttachmentsScreenState();
}

class _CalendarAttachmentsScreenState extends State<CalendarAttachmentsScreen> {
  final _picker = ImagePicker();
  String _month = DateFormat('yyyy-MM').format(DateTime.now());
  String _selectedDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
  Map<String, List<dynamic>> _byDate = {};
  bool _loading = true;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/uploads/calendar', query: {'month': _month});
      final raw = Map<String, dynamic>.from((res['byDate'] as Map?) ?? {});
      _byDate = raw.map((k, v) => MapEntry(k, List<dynamic>.from(v as List)));
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _shiftMonth(int delta) {
    final dt = DateTime.parse('$_month-01');
    final next = DateTime(dt.year, dt.month + delta, 1);
    setState(() {
      _month = DateFormat('yyyy-MM').format(next);
      _selectedDate = '$_month-01';
    });
    _load();
  }

  Future<void> _attachFile(ImageSource source) async {
    final picked = await _picker.pickImage(source: source, imageQuality: 75, maxWidth: 1600);
    if (picked == null) return;
    final titleCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('फाइल जोड़ें — $_selectedDate'),
        content: TextField(
          controller: titleCtrl,
          decoration: const InputDecoration(labelText: 'फाइल का नाम / विवरण'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('रद्द')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('अपलोड'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _uploading = true);
    try {
      final bytes = await picked.readAsBytes();
      final tokenRes = await ApiClient.uploadBytes(
        bytes: bytes,
        filename: picked.name.isNotEmpty ? picked.name : 'calendar_${_selectedDate}.jpg',
        entityType: 'calendar',
        entityId: _selectedDate,
        category: 'document',
        date: _selectedDate,
        title: titleCtrl.text.trim().isNotEmpty ? titleCtrl.text.trim() : null,
      );
      // Reload calendar after upload
      if (tokenRes['success'] == true) {
        await _load();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('फाइल कैलेंडर पर जुड़ गई!'), backgroundColor: AppColors.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.parse('$_month-01');
    final daysInMonth = DateTime(dt.year, dt.month + 1, 0).day;
    final selectedItems = _byDate[_selectedDate] ?? [];

    return _loading
        ? const LoadingView()
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Month Header
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
                    Text(
                      DateFormat('MMMM yyyy').format(dt),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Calendar Grid
              AppCard(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: List.generate(daysInMonth, (i) {
                    final day = i + 1;
                    final dStr = '$_month-${day.toString().padLeft(2, '0')}';
                    final hasFiles = (_byDate[dStr]?.isNotEmpty ?? false);
                    final isSelected = dStr == _selectedDate;
                    return InkWell(
                      onTap: () => setState(() => _selectedDate = dStr),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primary
                              : hasFiles
                                  ? AppColors.successLight
                                  : AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primary
                                : hasFiles
                                    ? AppColors.success
                                    : AppColors.border,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$day',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isSelected ? Colors.white : AppColors.text,
                              ),
                            ),
                            if (hasFiles)
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: isSelected ? Colors.white : AppColors.success,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 14),

              // Attach Buttons for Selected Date
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.camera_alt),
                      label: Text(_uploading ? 'अपलोड...' : 'फोटो खींचें'),
                      onPressed: _uploading ? null : () => _attachFile(ImageSource.camera),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                      icon: const Icon(Icons.attach_file),
                      label: const Text('गैलरी / फाइल'),
                      onPressed: _uploading ? null : () => _attachFile(ImageSource.gallery),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Text(
                '$_selectedDate की फाइलें (${selectedItems.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (selectedItems.isEmpty)
                const AppCard(child: Text('इस तारीख को कोई फाइल अटैच नहीं है।'))
              else
                ...selectedItems.map((raw) {
                  final a = Map<String, dynamic>.from(raw as Map);
                  final rawUrl = a['url']?.toString() ?? '';
                  final url = rawUrl.startsWith('http') ? rawUrl : '${ApiConfig.baseUrl}$rawUrl';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                      child: Row(
                        children: [
                          const Icon(Icons.insert_drive_file_outlined, color: AppColors.primary, size: 28),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a['title']?.toString() ?? a['originalName']?.toString() ?? 'Attachment',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(a['category']?.toString() ?? 'document',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          const Icon(Icons.open_in_new, color: AppColors.textSecondary),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          );
  }
}
