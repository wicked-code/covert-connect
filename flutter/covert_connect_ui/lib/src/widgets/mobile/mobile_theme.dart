import 'package:covert_connect/src/utils/color_utils.dart';
import 'package:covert_connect/src/widgets/app_theme.dart';
import 'package:flutter/material.dart';

class MobileTheme extends StatelessWidget {
  const MobileTheme({super.key, required this.theme, required this.darkTheme, required this.builder});

  final ThemeData theme;
  final ThemeData darkTheme;
  final ThemeBuilder builder;

  @override
  Widget build(BuildContext context) {
    return builder(
      context,
      theme.copyWith(scaffoldBackgroundColor: darken(theme.colorScheme.surface.withValues(alpha: 1.0), 0.95, 0.95, theme.brightness)),
      darkTheme.copyWith(scaffoldBackgroundColor: darken(darkTheme.colorScheme.surface.withValues(alpha: 1.0), 0.7, 0.7, darkTheme.brightness)),
    );
  }
}
