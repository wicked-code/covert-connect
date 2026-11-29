import 'dart:io';

import 'package:covert_connect/src/widgets/app_theme.dart';
import 'package:flutter/material.dart';

class DesktopTheme extends StatelessWidget {
  const DesktopTheme({super.key, required this.theme, required this.darkTheme, required this.builder});

  final ThemeData theme;
  final ThemeData darkTheme;
  final ThemeBuilder builder;

  @override
  Widget build(BuildContext context) {
    const progressIndicatorTheme = ProgressIndicatorThemeData(
      constraints: BoxConstraints(minWidth: 22.0, minHeight: 22.0),
      strokeWidth: 3,
    );

    final background = Platform.isLinux ? null : Colors.transparent;
    return builder(
      context,
      theme.copyWith(scaffoldBackgroundColor: background, progressIndicatorTheme: progressIndicatorTheme),
      darkTheme.copyWith(scaffoldBackgroundColor: background, progressIndicatorTheme: progressIndicatorTheme),
    );
  }
}
