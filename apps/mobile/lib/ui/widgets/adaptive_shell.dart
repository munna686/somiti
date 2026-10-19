import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class ShellDestination {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badge;
  const ShellDestination(this.icon, this.selectedIcon, this.label, {this.badge = 0});
}

/// Bottom navigation bar on phones; a side rail on tablets and in the browser,
/// so the same screens work as a web admin panel.
class AdaptiveShell extends StatelessWidget {
  final StatefulNavigationShell shell;
  final List<ShellDestination> destinations;
  final Widget? railHeader;
  final Widget? railFooter;

  const AdaptiveShell({
    super.key,
    required this.shell,
    required this.destinations,
    this.railHeader,
    this.railFooter,
  });

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  Widget _icon(IconData icon, int badge) =>
      badge > 0 ? Badge(label: Text('$badge'), child: Icon(icon)) : Icon(icon);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 840) {
      return Scaffold(
        body: shell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: _go,
          destinations: [
            for (final d in destinations)
              NavigationDestination(icon: _icon(d.icon, d.badge), selectedIcon: _icon(d.selectedIcon, d.badge), label: d.label),
          ],
        ),
      );
    }
    final extended = width >= 1100;
    return Scaffold(
      body: Row(children: [
        NavigationRail(
          extended: extended,
          minExtendedWidth: 220,
          selectedIndex: shell.currentIndex,
          onDestinationSelected: _go,
          labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          leading: railHeader,
          trailing: railFooter == null
              ? null
              : Expanded(child: Align(alignment: Alignment.bottomCenter, child: railFooter)),
          destinations: [
            for (final d in destinations)
              NavigationRailDestination(
                  icon: _icon(d.icon, d.badge), selectedIcon: _icon(d.selectedIcon, d.badge), label: Text(d.label)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: shell),
      ]),
    );
  }
}
