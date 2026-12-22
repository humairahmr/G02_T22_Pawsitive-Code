import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_profile_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_saved_screen.dart';

void main() {
  testWidgets('Saved opens from Profile and Back returns to Profile', (
    tester,
  ) async {
    final session = CustomerSession.instance;
    final previous = session.isAuthenticated;
    addTearDown(() => session.isAuthenticated = previous);
    session.isAuthenticated = true;
    final router = GoRouter(
      initialLocation: '/customer/profile',
      routes: [
        GoRoute(
          path: '/customer/profile',
          builder: (_, _) => const CustomerProfileScreen(),
        ),
        GoRoute(
          path: '/customer/saved',
          builder: (_, _) => const CustomerSavedScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Saved'), 250);
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerSavedScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CustomerProfileScreen), findsOneWidget);
  });
}
