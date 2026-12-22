import 'dart:typed_data';

import 'package:covert_connect/src/utils/color_utils.dart';
import 'package:covert_connect/src/widgets/text_with_tooltip.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:installed_apps/installed_apps.dart';

class AppListAndroid extends StatefulWidget {
  const AppListAndroid({super.key, required this.apps, required this.selected, required this.onSelect});

  final List<AppInfo> apps;
  final List<AppInfo> selected;
  final ValueChanged<AppInfo> onSelect;

  @override
  State<AppListAndroid> createState() => _AppListAndroidState();
}

class _AppListAndroidState extends State<AppListAndroid> {
  List<AppInfo> get apps => widget.apps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final borderRadius = BorderRadius.circular(8);
    final headerTextStyle = GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700);

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: theme.dividerColor, width: 1),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(color: colorScheme.surface),
              child: Row(
                children: [
                  SizedBox(width: 42),
                  Expanded(
                    flex: 20,
                    child: Padding(
                      padding: EdgeInsets.only(top: 9, bottom: 9),
                      child: Text("App", style: headerTextStyle),
                    ),
                  ),
                  Expanded(flex: 20, child: Text("Package", style: headerTextStyle)),
                ],
              ),
            ),
            Flexible(
              child: AnimatedSwitcher(
                duration: Durations.long1,
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                child: apps.isEmpty
                    ? Container()
                    : _AppTable(apps: apps, selected: widget.selected, onTap: widget.onSelect),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppTable extends StatefulWidget {
  const _AppTable({required this.apps, required this.selected, required this.onTap});

  final List<AppInfo> apps;
  final List<AppInfo> selected;
  final ValueChanged<AppInfo> onTap;

  @override
  State<_AppTable> createState() => _AppTableState();
}

class _AppTableState extends State<_AppTable> {
  List<AppInfo> get apps => widget.apps;

  void _onTap(int index) {
    widget.onTap(widget.apps[index]);
  }

  Color _highlightRow(Color color, Color highlightColor, AppInfo info) {
    if (!widget.selected.contains(info)) {
      return color;
    }

    return Color.alphaBlend(highlightColor, color);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final cellTextStyle = GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w400);

    final selectedColor = colorScheme.primary.withValues(alpha: 0.07);

    Color rowColorEven = darken(colorScheme.surface, 0.95, 1.05, theme.brightness).withValues(alpha: 0.57);
    return CustomScrollView(
      slivers: <Widget>[
        SliverList(
          delegate: SliverChildBuilderDelegate((BuildContext context, int index) {
            final info = widget.apps[index];
            return Container(
              decoration: BoxDecoration(
                color: _highlightRow(index % 2 == 0 ? rowColorEven : colorScheme.surface, selectedColor, info),
                border: Border(top: BorderSide(color: theme.dividerColor, width: 1)),
              ),
              child: GestureDetector(
                onTap: () => _onTap(index),
                behavior: HitTestBehavior.opaque,
                child: Row(
                  children: [
                    SizedBox(width: 42, height: 40, child: _Icon(info: info)),
                    Expanded(flex: 20, child: TextWithTooltip(info.name, style: cellTextStyle)),
                    Expanded(
                      flex: 20,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: TextWithTooltip(info.packageName.replaceFirst("com.", ""), style: cellTextStyle),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }, childCount: widget.apps.length),
        ),
      ],
    );
  }
}

class _Icon extends StatefulWidget {
  const _Icon({required this.info});

  final AppInfo info;

  @override
  State<_Icon> createState() => _IconState();
}

class _IconState extends State<_Icon> {
  Uint8List? _icon;

  Future<void> _loadIcon() async {
    final fullInfo = await InstalledApps.getAppInfo(widget.info.packageName);
    if (!mounted) return;

    setState(() {
      _icon = fullInfo?.icon;
    });
  }

  @override
  void didUpdateWidget(covariant _Icon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.info.packageName != widget.info.packageName) {
      _loadIcon();
    }
  }

  @override
  void initState() {
    super.initState();
    _loadIcon();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Durations.short2,
      child: Container(
        key: ValueKey(_icon),
        child: _icon != null ? Center(child: Image.memory(_icon!, width: 32)) : const SizedBox.shrink(),
      ),
    );
  }
}
