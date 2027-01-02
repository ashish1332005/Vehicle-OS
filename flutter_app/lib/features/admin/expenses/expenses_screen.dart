import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/api_config.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/services/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/delete_helper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/photo_viewer_dialog.dart';
import '../../../core/widgets/status_badge.dart';
import 'expense_form_screen.dart';
import 'fuel_efficiency_screen.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  String _categoryFilter = 'all';
  String? _vehicleFilter;
  String? _driverFilter;

  Future<void> _viewBillPhoto(String expenseId, String title, {String? directUrl}) async {
    if (directUrl != null && directUrl.trim().isNotEmpty) {
      await showFullPhotoDialog(context, directUrl, title: 'बिल फोटो — $title');
      return;
    }
    try {
      final res = await ApiClient.get('/uploads', query: {'entityType': 'expense', 'entityId': expenseId});
      final rows = res['data'] as List<dynamic>? ?? [];
      if (!mounted) return;
      if (rows.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('इस खर्च के साथ कोई बिल फोटो अपलोड नहीं है।'), backgroundColor: AppColors.warning),
        );
        return;
      }
      final first = rows.first as Map;
      final rawUrl = (first['fileUrl'] ?? first['url'] ?? '').toString();
      if (rawUrl.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('फ़ोटो लिंक उपलब्ध नहीं है।'), backgroundColor: AppColors.warning),
        );
        return;
      }
      await showFullPhotoDialog(context, rawUrl, title: 'बिल फोटो — $title');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final filtered = data.expenses.where((e) {
      if (_categoryFilter != 'all' && e.categoryKey != _categoryFilter) return false;
      if (_vehicleFilter != null && e.vehicleId != _vehicleFilter) return false;
      if (_driverFilter != null && e.driverId != _driverFilter) return false;
      return true;
    }).toList();
    final total = filtered.fold<double>(0, (s, e) => s + e.amount);

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                AppCard(
                  color: AppColors.dangerLight,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('कुल खर्च (Total Expenses)',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                      Text('₹${total.toStringAsFixed(0)} (${filtered.length} एंट्री)',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.danger)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        icon: const Icon(Icons.local_gas_station, color: AppColors.warning, size: 18),
                        label: const Text('डीज़ल एवरेज', style: TextStyle(fontWeight: FontWeight.w800)),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const FuelEfficiencyScreen()),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.danger,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('नया खर्च जोड़ें', style: TextStyle(fontWeight: FontWeight.w800)),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('सभी'),
                    selected: _categoryFilter == 'all',
                    selectedColor: AppColors.darkNavy,
                    labelStyle: TextStyle(color: _categoryFilter == 'all' ? Colors.white : AppColors.text),
                    onSelected: (_) => setState(() => _categoryFilter = 'all'),
                  ),
                ),
                ...data.expenseCategories.map((c) {
                  final key = c['key'].toString();
                  final selected = _categoryFilter == key;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(c['nameHi']?.toString() ?? key),
                      selected: selected,
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(color: selected ? Colors.white : AppColors.text),
                      onSelected: (_) => setState(() => _categoryFilter = key),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    value: _vehicleFilter,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'गाड़ी चुनें',
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('सभी गाड़ियाँ')),
                      ...data.vehicles.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))),
                    ],
                    onChanged: (v) => setState(() => _vehicleFilter = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    value: _driverFilter,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'ड्राइवर चुनें',
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('सभी ड्राइवर')),
                      ...data.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name))),
                    ],
                    onChanged: (v) => setState(() => _driverFilter = v),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? EmptyState(
                    icon: Icons.account_balance_wallet_outlined,
                    message: 'कोई खर्च रिकॉर्ड नहीं मिला',
                    actionLabel: 'खर्च जोड़ें',
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => data.loadExpenses(),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) {
                        final e = filtered[i];
                        return AppCard(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppColors.dangerLight,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.receipt_outlined, color: AppColors.danger),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(e.categoryNameHi ?? e.categoryKey,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                    Text(
                                      '${e.date} • ${e.vehicleName ?? "सामान्य"}${e.driverName != null ? " • ${e.driverName}" : ""}',
                                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                    ),
                                    if (e.description != null && e.description!.isNotEmpty)
                                      Text(e.description!, style: const TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '₹${e.amount.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.danger,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'बिल फोटो देखें',
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.only(left: 6),
                                        icon: Icon(
                                          Icons.image_outlined,
                                          size: 19,
                                          color: (e.billPhotoUrl?.isNotEmpty == true)
                                              ? AppColors.success
                                              : AppColors.textMuted,
                                        ),
                                        onPressed: () => _viewBillPhoto(
                                          e.id,
                                          e.categoryNameHi ?? e.categoryKey,
                                          directUrl: e.billPhotoUrl,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit',
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.only(left: 6),
                                        icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.darkNavy),
                                        onPressed: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => ExpenseFormScreen(expense: e)),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete (Backup)',
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.only(left: 6),
                                        icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                                        onPressed: () => deleteWithBackup(
                                          context,
                                          apiPath: '/expenses/${e.id}',
                                          entityType: 'expense',
                                          originalId: e.id,
                                          label: '${e.categoryNameHi ?? e.categoryKey} — ₹${e.amount.toStringAsFixed(0)}',
                                          onSuccess: () => data.loadAll(),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  StatusBadge.info(e.paymentMode.toUpperCase()),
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
