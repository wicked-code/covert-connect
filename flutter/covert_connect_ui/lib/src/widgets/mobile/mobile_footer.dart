import 'package:covert_connect/src/utils/svg.dart';
import 'package:flutter/material.dart';

class MobileFooter extends StatelessWidget {
  const MobileFooter({super.key, required this.tabController});

  final TabController tabController;

  @override
  Widget build(BuildContext context) {
    final double bottomNavHeight = MediaQuery.paddingOf(context).bottom;

    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomNavHeight),
      child: TabBar(
        controller: tabController,
        labelColor: theme.colorScheme.secondary,
        indicatorColor: theme.colorScheme.secondary,
        // indicatorAlignment: TabBarIndicatorAlignment.top,
        indicator: BoxDecoration(
          border: Border(top: BorderSide(color:  theme.colorScheme.secondary, width: 3.0)),
          borderRadius: BorderRadius.only(topLeft: Radius.circular(3.0), topRight: Radius.circular(3.0)),
        ),
        dividerColor: Colors.transparent,
        tabs: [
          Tab(text: "Status"),
          Tab(text: "Routes"),
          Tab(text: "Apps"),
          Tab(
            icon: buildSvg(
              "assets/icons/settings2.svg",
              width: 20,
              height: 20,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.81),
            ),
            text: "Settings",
          ),
        ],
      ),
    );
  }
}
