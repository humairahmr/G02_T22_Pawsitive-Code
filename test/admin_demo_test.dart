import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/main_demo.dart' as demo;
import 'package:pbs_pawsitivecode/features/admin/admin_dashboard_screen.dart';

void main() {
  testWidgets('demo resizes, rejects wrong password and opens dashboard', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.reset);
    demo.main();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(TextFormField).first).width,
      lessThanOrEqualTo(480),
    );
    tester.view.physicalSize = const Size(360, 520);
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.showKeyboard(find.byType(TextFormField).first);
    await tap('Use demo admin');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('admin@example.com'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'wrongpass');
    await tap('Login');
    expect(find.text('Use the demo admin credentials.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextFormField).first);
    await tap('Use demo admin');
    expect(tester.testTextInput.isVisible, isFalse);
    await tap('Login');
    expect(find.byType(AdminDashboardScreen), findsOneWidget);
  });
}
