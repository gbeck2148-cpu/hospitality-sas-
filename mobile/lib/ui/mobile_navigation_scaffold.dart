import 'package:flutter/material.dart';

import 'mobile_theme.dart';

class MobileNavigationScaffold extends StatelessWidget {
  const MobileNavigationScaffold({
    super.key,
    required this.body,
    required this.selectedIndex,
    required this.destinations,
    required this.onDestinationSelected,
    this.appBar,
  });

  static const compactBreakpoint = MobileLayout.compactNavigationWidth;
  static const maxContentWidth = MobileLayout.maxContentWidth;

  final PreferredSizeWidget? appBar;
  final Widget body;
  final int selectedIndex;
  final List<NavigationDestination> destinations;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < compactBreakpoint;
      return Scaffold(
        appBar: appBar,
        body: compact
            ? body
            : Row(
                children: [
                  NavigationRail(
                    selectedIndex: selectedIndex,
                    onDestinationSelected: onDestinationSelected,
                    labelType:
                        constraints.maxWidth >=
                            MobileLayout.expandedNavigationWidth
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    extended:
                        constraints.maxWidth >=
                        MobileLayout.expandedNavigationWidth,
                    minWidth: MobileTouchTarget.navigationRailMinWidth,
                    destinations: [
                      for (final destination in destinations)
                        NavigationRailDestination(
                          icon: destination.icon,
                          selectedIcon:
                              destination.selectedIcon ?? destination.icon,
                          label: Text(destination.label),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: MobileLayout.dividerExtent),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: maxContentWidth,
                        ),
                        child: SizedBox.expand(child: body),
                      ),
                    ),
                  ),
                ],
              ),
        bottomNavigationBar: compact
            ? NavigationBar(
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                destinations: destinations,
              )
            : null,
      );
    },
  );
}
