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
  bool _filtersExpanded = false;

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
    final hasActiveFilters = _categoryFilter != 'all' || _vehicleFilter != null || _driverFilter != null;

    return Scaffold(
      body: Column(
        children: [
          // Collapsible Header (Default Collapsed -> 80% screen for clean cards!)
          Container(
            color: AppColors.card,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.dangerLight,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.danger.withOpacity(0.3)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'कुल खर्च (${filtered.length} एंट्री)',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                            ),
                            Text(
                              '₹${total.toStringAsFixed(0)}',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.danger),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _filtersExpanded = !_filtersExpanded),
                      child: Container(
                        height: 46,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: (_filtersExpanded || hasActiveFilters) ? AppColors.darkNavy : AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.darkNavy.withOpacity(0.25)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              hasActiveFilters ? 'फ़िल्टर •' : 'फ़िल्टर',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: (_filtersExpanded || hasActiveFilters) ? AppColors.primary : AppColors.darkNavy,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _filtersExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                              size: 18,
                              color: (_filtersExpanded || hasActiveFilters) ? AppColors.primary : AppColors.darkNavy,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('खर्च', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
                      ),
                    ),
                  ],
                ),
                if (_filtersExpanded) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                      icon: const Icon(Icons.local_gas_station, color: AppColors.warning, size: 17),
                      label: const Text('⛽ डीज़ल एवरेज रिपोर्ट देखें', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const FuelEfficiencyScreen()),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: const Text('सभी', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                            selected: _categoryFilter == 'all',
                            selectedColor: AppColors.darkNavy,
                            labelStyle: TextStyle(color: _categoryFilter == 'all' ? AppColors.primary : AppColors.darkNavy),
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _categoryFilter = 'all'),
                          ),
                        ),
                        ...data.expenseCategories.map((c) {
                          final key = c['key'].toString();
                          final selected = _categoryFilter == key;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(c['nameHi']?.toString() ?? key,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                              selected: selected,
                              selectedColor: AppColors.darkNavy,
                              labelStyle: TextStyle(color: selected ? AppColors.primary : AppColors.darkNavy),
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setState(() => _categoryFilter = key),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: _vehicleFilter,
                          isDense: true,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'गाड़ी चुनें',
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('सभी गाड़ियाँ', style: TextStyle(fontSize: 12))),
                            ...data.vehicles.map((v) => DropdownMenuItem(
                                  value: v.id,
                                  child: Text(v.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                )),
                          ],
                          onChanged: (v) => setState(() => _vehicleFilter = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: _driverFilter,
                          isDense: true,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'ड्राइवर चुनें',
                            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('सभी ड्राइवर', style: TextStyle(fontSize: 12))),
                            ...data.drivers.map((d) => DropdownMenuItem(
                                  value: d.id,
                                  child: Text(d.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
                                )),
                          ],
                          onChanged: (v) => setState(() => _driverFilter = v),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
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
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) {
                        final e = filtered[i];
                        return AppCard(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Row 1: Category Name + Amount + Mode Badge (Never squished!)
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(7),
                                    decoration: BoxDecoration(
                                      color: AppColors.dangerLight,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.receipt_outlined, color: AppColors.danger, size: 18),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      e.categoryNameHi ?? e.categoryKey,
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.darkNavy),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '₹${e.amount.toStringAsFixed(0)}',
                                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.danger),
                                  ),
                                  const SizedBox(width: 6),
                                  StatusBadge.info(e.paymentMode.toUpperCase()),
                                ],
                              ),
                              const SizedBox(height: 6),
                              // Row 2: Date, Vehicle, Driver & Full Description cleanly on full width
                              Text(
                                '${e.date} • ${e.vehicleName ?? "सामान्य"}${e.driverName != null ? " • ${e.driverName}" : ""}',
                                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              if (e.description != null && e.description!.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  e.description!,
                                  style: const TextStyle(fontSize: 12, color: AppColors.darkNavy),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                              const Divider(height: 12),
                              // Row 3: Clean Action Bar (Photo, Edit, Delete)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                    icon: Icon(
                                      Icons.image_outlined,
                                      size: 16,
                                      color: (e.billPhotoUrl?.isNotEmpty == true)
                                          ? AppColors.success
                                          : AppColors.textMuted,
                                    ),
                                    label: Text(
                                      'फोटो',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: (e.billPhotoUrl?.isNotEmpty == true)
                                            ? AppColors.success
                                            : AppColors.textSecondary,
                                      ),
                                    ),
                                    onPressed: () => _viewBillPhoto(
                                      e.id,
                                      e.categoryNameHi ?? e.categoryKey,
                                      directUrl: e.billPhotoUrl,
                                    ),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                    icon: const Icon(Icons.edit_outlined, size: 16, color: AppColors.darkNavy),
                                    label: const Text('एडिट',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => ExpenseFormScreen(expense: e)),
                                    ),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                    icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.danger),
                                    label: const Text('हटाएं',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.danger)),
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
