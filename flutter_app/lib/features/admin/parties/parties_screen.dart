import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/voice_search_field.dart';
import 'party_detail_screen.dart';
import 'party_form_screen.dart';
import 'due_reminders_screen.dart';

class PartiesScreen extends StatefulWidget {
  const PartiesScreen({super.key});

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  String _filter = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final lang = context.watch<AuthProvider>().language;

    final filtered = data.parties.where((p) {
      if (_filter == 'due' && p.dueAmount <= 0) return false;
      if (_filter == 'high' && p.dueAmount < 10000) return false;
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.fatherName?.toLowerCase().contains(q) ?? false) ||
          (p.caste?.toLowerCase().contains(q) ?? false) ||
          (p.village?.toLowerCase().contains(q) ?? false) ||
          (p.mobile?.contains(q) ?? false);
    }).toList()
      ..sort((a, b) => _filter == 'all' ? 0 : b.dueAmount.compareTo(a.dueAmount));

    final chips = [
      ('all', 'सभी (${data.parties.length})'),
      ('due', 'बकाया (${data.parties.where((p) => p.dueAmount > 0).length})'),
      ('high', '₹10,000+ बाकी (${data.parties.where((p) => p.dueAmount >= 10000).length})'),
    ];

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: VoiceSearchField(
                    controller: _searchCtrl,
                    language: lang,
                    hintText: 'नाम, गाँव, पिता का नाम या बोलकर खोजें...',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                  icon: const Icon(Icons.chat, color: AppColors.success, size: 18),
                  label: const Text('रिमाइंडर'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DueRemindersScreen()),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(minimumSize: const Size(110, 52)),
                  icon: const Icon(Icons.person_add),
                  label: const Text('पार्टी'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PartyFormScreen()),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: chips.map((item) {
                final selected = _filter == item.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: selected,
                    selectedColor: AppColors.primary,
                    label: Text(
                      item.$2,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: selected ? AppColors.darkNavy : AppColors.text,
                      ),
                    ),
                    onSelected: (_) => setState(() => _filter = item.$1),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => data.loadParties(),
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final p = filtered[i];
                  return AppCard(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => PartyDetailScreen(party: p)),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: AppColors.primaryLight,
                          child: Text(
                            p.name.isNotEmpty ? p.name[0].toUpperCase() : 'P',
                            style: const TextStyle(color: AppColors.darkNavy, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                              Text(
                                '${p.fatherName != null ? "पिता: ${p.fatherName} • " : ""}${p.caste != null ? "${p.caste} • " : ""}${p.village ?? ""} ${p.mobile ?? ""}',
                                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                              ),
                              Text(
                                'काम: ₹${p.totalWork.toStringAsFixed(0)} • जमा: ₹${p.totalPaid.toStringAsFixed(0)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text('बाकी (Due)', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                            Text(
                              '₹${p.dueAmount.toStringAsFixed(0)}',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: p.dueAmount > 0 ? AppColors.danger : AppColors.success,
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
