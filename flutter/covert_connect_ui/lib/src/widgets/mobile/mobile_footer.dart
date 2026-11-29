import 'package:covert_connect/src/utils/svg.dart';
import 'package:flutter/material.dart';

class MobileFooter extends StatelessWidget {
  const MobileFooter({super.key, required this.tabController});

  final TabController tabController;

  @override
  Widget build(BuildContext context) {
    final double bottomNavHeight = MediaQuery.paddingOf(context).bottom;

    final theme = Theme.of(context);
    final color = theme.colorScheme.secondary;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomNavHeight),
      child: Stack(
        children: [
          Positioned(left: 0, right: 0, top: 0, child: Container(height: 1, color: theme.dividerColor)),
          TabBar(
            controller: tabController,
            labelColor: color,
            indicatorColor: color,
            indicator: _TopTabIndicator(color: color),
            dividerColor: Colors.transparent,
            tabs: [
              _Tab(icon: "assets/icons/tab-status-gauge.svg", text: "Status"),
              _Tab(icon: "assets/icons/tab-routes-shuffle.svg", text: "Routes"),
              _Tab(icon: "assets/icons/tab-apps-grid.svg", text: "Apps"),
              _Tab(icon: "assets/icons/settings2.svg", text: "Settings"),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.icon, required this.text});

  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Tab(
      icon: Builder(builder: (context) => buildSvg(icon, width: 20, height: 20, color: IconTheme.of(context).color)),
      text: text,
    );
  }
}

/// Mirror of Material's underline indicator: a bar along the top edge with rounded bottom corners.
class _TopTabIndicator extends Decoration {
  const _TopTabIndicator({required this.color});

  final Color color;
  final double thickness = 3.0;
  final double radius = 3.0;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _TopTabIndicatorPainter(this, onChanged);
}

class _TopTabIndicatorPainter extends BoxPainter {
  _TopTabIndicatorPainter(this.decoration, super.onChanged);

  final _TopTabIndicator decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;

    final rect = Rect.fromLTWH(offset.dx, offset.dy, size.width, decoration.thickness);
    final corner = Radius.circular(decoration.radius);
    canvas.drawRRect(
      RRect.fromRectAndCorners(rect, bottomLeft: corner, bottomRight: corner),
      Paint()..color = decoration.color,
    );
  }
}
