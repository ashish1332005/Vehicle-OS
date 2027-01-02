import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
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
  String _accountTab = 'regular'; // regular | walkin
  String _villageFilter = 'ALL';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppDataProvider>();
    final lang = context.watch<AuthProvider>().language;

    final regularCount = data.parties.where((p) => !p.isWalkIn).length;
    final walkInCount = data.parties.where((p) => p.isWalkIn).length;
    final villages = data.parties
        .map((p) => (p.village ?? '').trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final tabParties = data.parties
        .where((p) => _accountTab == 'walkin' ? p.isWalkIn : !p.isWalkIn)
        .toList();

    final filtered = tabParties.where((p) {
      if (_villageFilter != 'ALL' && (p.village ?? '').trim() != _villageFilter) return false;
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
      ('all', 'सभी (${tabParties.length})'),
      ('due', 'बकाया (${tabParties.where((p) => p.dueAmount > 0).length})'),
      ('high', '₹10,000+ बाकी (${tabParties.where((p) => p.dueAmount >= 10000).length})'),
    ];

    return Scaffold(
      body: Column(
        children: [
          // 2 Clean Top Tabs: Regular Parties vs Walk-In Cash (Rokdi) Customers
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    selected: _accountTab == 'regular',
                    selectedColor: AppColors.primary,
                    label: Center(
                      child: Text(
                        '👤 पक्की पार्टियाँ ($regularCount)',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppColors.darkNavy),
                      ),
                    ),
                    onSelected: (_) => setState(() => _accountTab = 'regular'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    selected: _accountTab == 'walkin',
                    selectedColor: AppColors.darkNavy,
                    label: Center(
                      child: Text(
                        '💵 रोकड़ी ग्राहक ($walkInCount)',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: _accountTab == 'walkin' ? AppColors.primary : AppColors.darkNavy,
                        ),
                      ),
                    ),
                    onSelected: (_) => setState(() => _accountTab = 'walkin'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Column(
              children: [
                VoiceSearchField(
                  controller: _searchCtrl,
                  language: lang,
                  hintText: 'नाम, गाँव, पिता का नाम या बोलकर खोजें...',
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                        icon: const Icon(Icons.chat, color: AppColors.success, size: 18),
                        label: const Text('तकादा रिमाइंडर', style: TextStyle(fontWeight: FontWeight.w800)),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const DueRemindersScreen()),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(minimumSize: const Size(0, 46)),
                        icon: const Icon(Icons.person_add, size: 18),
                        label: const Text('नई पार्टी जोड़ें', style: TextStyle(fontWeight: FontWeight.w800)),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const PartyFormScreen()),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (villages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: DropdownButtonFormField<String>(
                value: villages.contains(_villageFilter) ? _villageFilter : 'ALL',
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'गाँव के हिसाब से छांटें (Dropdown)',
                  prefixIcon: Icon(Icons.location_city_outlined, size: 18),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('सभी गाँव')),
                  ...villages.map((v) => DropdownMenuItem(value: v, child: Text(v))),
                ],
                onChanged: (v) => setState(() => _villageFilter = v ?? 'ALL'),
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
              child: (_query.trim().isEmpty && _villageFilter == 'ALL' && filtered.length > 6)
                  ? _buildVillageGroupedList(context, filtered)
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) => _buildPartyCard(context, filtered[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVillageGroupedList(BuildContext context, List<dynamic> parties) {
    final Map<String, List<dynamic>> byVillage = {};
    for (final p in parties) {
      final v = (p.village?.toString().trim().isNotEmpty == true) ? p.village.toString().trim() : 'अन्य गाँव';
      byVillage.putIfAbsent(v, () => []).add(p);
    }
    final sortedVillages = byVillage.keys.toList()
      ..sort((a, b) {
        final dueA = byVillage[a]!.fold<double>(0, (s, p) => s + (p.dueAmount > 0 ? p.dueAmount : 0));
        final dueB = byVillage[b]!.fold<double>(0, (s, p) => s + (p.dueAmount > 0 ? p.dueAmount : 0));
        if (dueB != dueA) return dueB.compareTo(dueA);
        return a.compareTo(b);
      });

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: sortedVillages.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final vName = sortedVillages[i];
        final list = byVillage[vName]!;
        final vDue = list.fold<double>(0, (s, p) => s + (p.dueAmount > 0 ? p.dueAmount : 0));
        return AppCard(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            initiallyExpanded: i == 0 && sortedVillages.length <= 3,
            tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            leading: CircleAvatar(
              backgroundColor: AppColors.primaryLight,
              child: const Icon(Icons.location_city, color: AppColors.darkNavy, size: 20),
            ),
            title: Text(vName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            subtitle: Text('${list.length} पार्टियाँ', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            trailing: Text(
              vDue > 0 ? 'बाकी ₹${vDue.toStringAsFixed(0)}' : 'साफ ✓',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: vDue > 0 ? AppColors.danger : AppColors.success,
              ),
            ),
            children: list
                .map((p) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _buildPartyCard(context, p),
                    ))
                .toList(),
          ),
        );
      },
    );
  }

  Widget _buildPartyCard(BuildContext context, dynamic p) {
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
          if (p.mobile != null && p.mobile!.trim().isNotEmpty)
            IconButton(
              tooltip: 'कॉल करें (${p.mobile})',
              icon: const Icon(Icons.call, color: AppColors.success, size: 22),
              onPressed: () => launchUrl(Uri.parse('tel:${p.mobile!.trim()}')),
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
  }
}
