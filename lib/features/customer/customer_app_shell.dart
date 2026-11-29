import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/design_tokens.dart';

class CustomerAppShell extends StatelessWidget {
  const CustomerAppShell({
    super.key,
    required this.location,
    required this.child,
  });

  final String location;
  final Widget child;

  static const _destinations = [
    _CustomerDestination('Home', Icons.home_filled, '/customer/home'),
    _CustomerDestination('Explore', Icons.search, '/customer/explore'),
    _CustomerDestination(
      'Booking',
      Icons.calendar_month_outlined,
      '/customer/booking',
    ),
    _CustomerDestination('Profile', Icons.person_outline, '/customer/profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final foundIndex = _destinations.indexWhere(
      (destination) => destination.path == location,
    );
    final selectedIndex = foundIndex < 0 ? 0 : foundIndex;

    const unselected = Color(0xFFD8D2C4);

    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: Row(
          children: [
            if (isWide) ...[
              NavigationRail(
                backgroundColor: DesignTokens.background,
                indicatorColor: DesignTokens.studioYellow,
                selectedIndex: selectedIndex,
                labelType: NavigationRailLabelType.all,
                selectedIconTheme: const IconThemeData(
                  color: DesignTokens.cardText,
                ),
                unselectedIconTheme: const IconThemeData(color: unselected),
                selectedLabelTextStyle: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: DesignTokens.studioYellow),
                unselectedLabelTextStyle: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: unselected),
                onDestinationSelected: (index) {
                  context.go(_destinations[index].path);
                },
                destinations: [
                  for (final destination in _destinations)
                    NavigationRailDestination(
                      icon: Icon(destination.icon),
                      label: Text(destination.label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1, color: Color(0xFF333333)),
            ],
            Expanded(child: child),
          ],
        ),
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBarTheme(
              data: NavigationBarThemeData(
                backgroundColor: DesignTokens.background,
                indicatorColor: DesignTokens.studioYellow,
                iconTheme: WidgetStateProperty.resolveWith(
                  (states) => IconThemeData(
                    color: states.contains(WidgetState.selected)
                        ? DesignTokens.cardText
                        : unselected,
                  ),
                ),
                labelTextStyle: WidgetStateProperty.resolveWith(
                  (states) => TextStyle(
                    fontSize: 12,
                    color: states.contains(WidgetState.selected)
                        ? DesignTokens.studioYellow
                        : unselected,
                  ),
                ),
              ),
              child: NavigationBar(
                selectedIndex: selectedIndex,
                onDestinationSelected: (index) {
                  context.go(_destinations[index].path);
                },
                destinations: [
                  for (final destination in _destinations)
                    NavigationDestination(
                      icon: Icon(destination.icon),
                      label: destination.label,
                    ),
                ],
              ),
            ),
    );
  }
}

class _CustomerDestination {
  const _CustomerDestination(this.label, this.icon, this.path);

  final String label;
  final IconData icon;
  final String path;
}
