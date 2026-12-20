import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color? backgroundColor;

  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.backgroundColor,
  });

  factory StatusBadge.success(String label) => StatusBadge(
        label: label,
        color: AppColors.success,
        backgroundColor: AppColors.successLight,
      );

  factory StatusBadge.warning(String label) => StatusBadge(
        label: label,
        color: const Color(0xFFB45309),
        backgroundColor: AppColors.warningLight,
      );

  factory StatusBadge.danger(String label) => StatusBadge(
        label: label,
        color: AppColors.danger,
        backgroundColor: AppColors.dangerLight,
      );

  factory StatusBadge.info(String label) => StatusBadge(
        label: label,
        color: AppColors.primary,
        backgroundColor: AppColors.infoLight,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor ?? color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
