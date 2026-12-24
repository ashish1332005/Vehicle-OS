import 'package:flutter/material.dart';

/// JCB / Construction Yellow + White + Charcoal color psychology palette.
/// ZERO blue — built for maximum outdoor sunlight visibility and KhataBook clarity.
class AppColors {
  AppColors._();

  // Primary Brand: JCB Caterpillar Yellow
  static const Color primary = Color(0xFFF59E0B);
  static const Color primaryDark = Color(0xFFD97706);
  static const Color primaryLight = Color(0xFFFEF3C7);

  // Dark Contrast: Warm Charcoal (zero blue tint)
  static const Color darkNavy = Color(0xFF1F2937);
  static const Color background = Color(0xFFFAFAF9);
  static const Color card = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE7E5E4);

  // Semantic KhataBook Colors
  static const Color success = Color(0xFF16A34A); // Jama / Running / Verified
  static const Color successLight = Color(0xFFDCFCE7);

  static const Color warning = Color(0xFFD97706); // Alert / Pending Bill
  static const Color warningLight = Color(0xFFFEF3C7);

  static const Color danger = Color(0xFFDC2626); // Udhaar / Due / Stop
  static const Color dangerLight = Color(0xFFFEE2E2);

  static const Color info = Color(0xFF92400E); // Warm Amber Info (no blue!)
  static const Color infoLight = Color(0xFFFEF3C7);

  static const Color text = Color(0xFF1C1917);
  static const Color textSecondary = Color(0xFF57534E);
  static const Color textMuted = Color(0xFFA8A29E);
}
