import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../theme/app_colors.dart';

class LanguageSwitcher extends StatelessWidget {
  final bool compact;
  const LanguageSwitcher({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final current = auth.language;

    const options = [
      ('hi', 'हिंदी'),
      ('gu', 'ગુજરાતી'),
      ('en', 'EN'),
    ];

    if (compact) {
      return PopupMenuButton<String>(
        initialValue: current,
        icon: const Icon(Icons.translate, color: AppColors.darkNavy),
        onSelected: (lang) => auth.setLanguage(lang),
        itemBuilder: (_) => options
            .map((o) => PopupMenuItem(value: o.$1, child: Text(o.$2)))
            .toList(),
      );
    }

    return Wrap(
      spacing: 8,
      children: options.map((o) {
        final selected = o.$1 == current;
        return ChoiceChip(
          label: Text(o.$2),
          selected: selected,
          selectedColor: AppColors.primary,
          labelStyle: TextStyle(
            color: selected ? Colors.white : AppColors.text,
            fontWeight: FontWeight.w600,
          ),
          onSelected: (_) => auth.setLanguage(o.$1),
        );
      }).toList(),
    );
  }
}
