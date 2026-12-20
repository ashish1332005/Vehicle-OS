import 'package:flutter/material.dart';

class ResponsiveLayout {
  static bool isDesktop(BuildContext context) =>
      MediaQuery.of(context).size.width >= 1024;

  static bool isTablet(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    return w >= 680 && w < 1024;
  }

  static bool isMobile(BuildContext context) =>
      MediaQuery.of(context).size.width < 680;

  static int gridColumns(BuildContext context, {int desktop = 4, int tablet = 2, int mobile = 1}) {
    if (isDesktop(context)) return desktop;
    if (isTablet(context)) return tablet;
    return mobile;
  }
}
