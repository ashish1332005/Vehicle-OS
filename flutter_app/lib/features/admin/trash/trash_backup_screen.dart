import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/empty_state.dart';

class TrashBackupScreen extends StatefulWidget {
  const TrashBackupScreen({super.key});

  @override
  State<TrashBackupScreen> createState() => _TrashBackupScreenState();
}

class _TrashBackupScreenState extends State<TrashBackupScreen> {
  String _filter = 'all';
  bool _loading = true;
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _counts = {};

  static const _filters = [
    ('all', 'सभी', Icons.delete_sweep_outlined),
    ('rent', 'किराया', Icons.receipt_long_outlined),
    ('expense', 'खर्च', Icons.account_balance_wallet_outlined),
    ('party', 'पार्टी', Icons.people_outline),
    ('vehicle', 'गाड़ी', Icons.agriculture_outlined),
    ('driver', 'ड्राइवर', Icons.badge_outlined),
    ('credit_part', 'उधार पार्ट्स', Icons.inventory_2_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.get('/trash', query: {'entityType': _filter});
      final raw = res['data'] as List<dynamic>? ?? [];
      _items = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      _counts = Map<String, dynamic>.from(res['counts'] as Map? ?? {});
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

  Future<void> _restore(Map<String, dynamic> item) async {
    try {
      await ApiClient.post('/trash/${item['id']}/restore');
      await _load();
      if (mounted) {
        await context.read<AppDataProvider>().loadAll();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"${item['title']}" वापस Restore हो गया!'),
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

  Future<void> _permanentDelete(Map<String, dynamic> item) async {
    final ok = await showConfirmDialog(
      context,
      title: 'हमेशा के लिए हटाएं?',
      message: '"${item['title']}" को हमेशा के लिए डिलीट किया जाएगा।\nइसे बाद में वापस नहीं लाया जा सकेगा!',
      confirmText: 'हाँ, हटाएं',
      cancelText: 'रद्द',
      confirmColor: AppColors.danger,
    );
    if (!ok) return;
    try {
      await ApiClient.delete('/trash/${item['id']}');
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('डेटा हमेशा के लिए हटा दिया गया।'), backgroundColor: AppColors.darkNavy),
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

  Future<void> _emptyTrash() async {
    final total = _items.length;
    if (total == 0) return;
    final ok = await showConfirmDialog(
      context,
      title: 'ट्रैश खाली करें?',
      message: 'दिखाई दे रहे सभी $total आइटम हमेशा के लिए हटा दिए जाएंगे!\nयह वापस नहीं आएगा।',
      confirmText: 'खाली करें',
      cancelText: 'रद्द',
      confirmColor: AppColors.danger,
    );
    if (!ok) return;
    try {
      await ApiClient.delete('/trash?entityType=$_filter');
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('डिलीट बैकअप खाली हो गया।'), backgroundColor: AppColors.darkNavy),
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

  (String, IconData, Color) _meta(String type) {
    switch (type) {
      case 'rent':
        return ('किराया', Icons.receipt_long_outlined, AppColors.success);
      case 'expense':
        return ('खर्च', Icons.account_balance_wallet_outlined, AppColors.danger);
      case 'party':
        return ('पार्टी', Icons.people_outline, AppColors.darkNavy);
      case 'vehicle':
        return ('गाड़ी', Icons.agriculture_outlined, AppColors.warning);
      case 'driver':
        return ('ड्राइवर', Icons.badge_outlined, AppColors.darkNavy);
      case 'credit_part':
        return ('उधार पार्ट्स', Icons.inventory_2_outlined, AppColors.warning);
      default:
        return (type, Icons.inventory_outlined, AppColors.textSecondary);
    }
  }

  String _formatDate(dynamic iso) {
    if (iso == null) return '-';
    final s = iso.toString();
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  @override
  Widget build(BuildContext context) {
    final allCount = (_counts['all'] ?? 0) as num;

    return Scaffold(
      body: Column(
        children: [
          // Header summary card
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: AppCard(
              color: AppColors.primaryLight,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.restore_from_trash, color: AppColors.darkNavy, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'डिलीट बैकअप (Recycle Bin)',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.darkNavy),
                        ),
                        Text(
                          'कुल $allCount डिलीट किए गए रिकॉर्ड सुरक्षित हैं',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  if (_items.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      icon: const Icon(Icons.delete_forever, size: 18),
                      label: const Text('खाली करें', style: TextStyle(fontWeight: FontWeight.w700)),
                      onPressed: _emptyTrash,
                    ),
                ],
              ),
            ),
          ),

          // Category filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: _filters.map((f) {
                final key = f.$1;
                final label = f.$2;
                final count = _counts[key] ?? 0;
                final selected = _filter == key;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: selected,
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.card,
                    side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
                    label: Text(
                      '$label ($count)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: selected ? AppColors.darkNavy : AppColors.text,
                      ),
                    ),
                    onSelected: (_) {
                      setState(() => _filter = key);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),

          // List
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? const EmptyState(
                        icon: Icons.verified_outlined,
                        message: 'डिलीट बैकअप खाली है!\nहटाया गया कोई भी डेटा यहाँ सुरक्षित दिखेगा।',
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: _items.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (ctx, i) {
                            final item = _items[i];
                            final (typeLabel, icon, color) = _meta(item['entityType']?.toString() ?? '');
                            final amt = item['amount'];

                            return AppCard(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(9),
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Icon(icon, color: color, size: 20),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item['title']?.toString() ?? '-',
                                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                            ),
                                            Text(
                                              '$typeLabel • ${item['subtitle'] ?? _formatDate(item['createdAt'])}',
                                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (amt != null)
                                        Text(
                                          '₹${(amt as num).toStringAsFixed(0)}',
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.darkNavy,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'हटाया: ${item['deletedByName'] ?? 'Admin'} • ${_formatDate(item['createdAt'])}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.success,
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 44),
                                          ),
                                          icon: const Icon(Icons.restore, size: 18),
                                          label: const Text('वापस लाएं', style: TextStyle(fontWeight: FontWeight.w700)),
                                          onPressed: () => _restore(item),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppColors.danger,
                                            side: const BorderSide(color: AppColors.danger),
                                            minimumSize: const Size(0, 44),
                                          ),
                                          icon: const Icon(Icons.delete_forever, size: 18),
                                          label: const Text('हमेशा हटाएं', style: TextStyle(fontWeight: FontWeight.w700)),
                                          onPressed: () => _permanentDelete(item),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
