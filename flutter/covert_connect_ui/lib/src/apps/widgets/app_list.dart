import 'package:covert_connect/src/apps/widgets/app_icon.dart';
import 'package:covert_connect/src/rust/api/desktop_apps.dart';
import 'package:covert_connect/src/utils/color_utils.dart';
import 'package:covert_connect/src/utils/svg.dart';
import 'package:covert_connect/src/widgets/hover.dart';
import 'package:covert_connect/src/widgets/text_with_tooltip.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppList extends StatelessWidget {
  const AppList({super.key, required this.apps, required this.appsDesktop, required this.onSelect});

  final List<RunningProcess> apps;
  final Map<String, DesktopAppInfo> appsDesktop;
  final ValueChanged<RunningProcess> onSelect;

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
                  Container(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 9, bottom: 9),
                      child: Text("App", style: headerTextStyle),
                    ),
                  ),
                  SizedBox(width: 64, child: Text("PID", style: headerTextStyle)),
                ],
              ),
            ),
            Flexible(
              child: AnimatedSwitcher(
                duration: Durations.long1,
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                child: apps.isEmpty ? Container() : buildTable(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildTable(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final cellTextStyle = GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w400);

    final selectedColor = colorScheme.primary.withValues(alpha: 0.05);

    Color rowColorEven = darken(colorScheme.surface, 0.95, 1.05, theme.brightness).withValues(alpha: 0.57);

    return CustomScrollView(
      slivers: <Widget>[
        SliverList(
          delegate: SliverChildBuilderDelegate((BuildContext context, int index) {
            final app = apps[index];
            final appDesktop = appsDesktop[app.path];

            final icon = appDesktop?.icon;
            final name = appDesktop?.displayName ?? app.path.split('/').last.split(r'\').last;
            final color = index.isEven ? rowColorEven : colorScheme.surface;
            return HoverBuilder(
              builder: (_, isHovering) => AnimatedContainer(
                duration: Durations.short1,
                curve: Curves.easeInOut,
                decoration: BoxDecoration(
                  color: isHovering ? Color.alphaBlend(selectedColor, color) : color,
                  border: Border(top: BorderSide(color: theme.dividerColor, width: 1)),
                ),
                child: GestureDetector(
                  onTap: () => onSelect(app),
                  child: Row(
                    children: [
                      SizedBox(width: 12),
                      if (icon != null) Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: AppIcon(icon),
                      ),
                      Expanded(
                        child: TextWithTooltip(name, style: cellTextStyle),
                      ),
                      SizedBox(
                        width: 16,
                        child: Tooltip(
                          message: app.path,
                          child: Container(
                            padding: const EdgeInsets.only(right: 0.5),
                            height: 28,
                            child: Center(
                              child: buildSvg(
                                width: 8,
                                height: 8,
                                "assets/icons/open-file.svg",
                                color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.4),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(app.pid.toString(), overflow: TextOverflow.ellipsis, style: cellTextStyle),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }, childCount: apps.length),
        ),
      ],
    );
  }
}
