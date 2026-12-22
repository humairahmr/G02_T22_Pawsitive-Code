@Tags(['admin_demo'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/main.dart' as demo;
import 'package:pbs_pawsitivecode/features/admin/admin_dashboard_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('demo resizes, rejects wrong password and opens dashboard', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.reset);
    await demo.main();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(TextFormField).first).width,
      lessThanOrEqualTo(480),
    );
    Color? buttonColor(String label) {
      final button = find.byWidgetPredicate((widget) => widget is FilledButton);
      final material = find.ancestor(
        of: find.text(label),
        matching: find.byType(Material),
      );
      expect(
        find.ancestor(of: find.text(label), matching: button),
        findsOneWidget,
      );
      return tester.widget<Material>(material.first).color;
    }

    expect(buttonColor('Use demo admin'), Colors.white);
    void checkButtonOrder() {
      expect(
        tester.getTopLeft(find.text('Use demo admin')).dy,
        greaterThan(tester.getBottomLeft(find.text('Login')).dy),
      );
    }

    final target = find.text('Use demo admin');
    Future<TestGesture> pressDemo() async {
      checkButtonOrder();
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      Color? labelColor() =>
          DefaultTextStyle.of(tester.element(target)).style.color;
      expect(buttonColor('Use demo admin'), Colors.white);
      expect(labelColor(), Colors.black);
      final gesture = await tester.startGesture(tester.getCenter(target));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(buttonColor('Use demo admin'), buttonColor('Login'));
      expect(labelColor(), Colors.white);
      return gesture;
    }

    final desktop = await pressDemo();
    await desktop.cancel();
    await tester.pumpAndSettle();
    expect(buttonColor('Use demo admin'), Colors.white);
    tester.view.physicalSize = const Size(360, 520);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'admin@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'wrongpass');
    await tester.ensureVisible(find.text('Login'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
    expect(find.text('Use the demo admin credentials.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextFormField).first);
    final phone = await pressDemo();
    await phone.up();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byType(AdminDashboardScreen), findsNothing);
    expect(find.text('admin@example.com'), findsOneWidget);
    expect(find.text('password123'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isFalse,
    );
    await tester.enterText(find.byType(TextFormField).last, 'changed123');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(AdminDashboardScreen), findsNothing);
    expect(find.text('Use the demo admin credentials.'), findsNothing);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('password123'), findsOneWidget);
    expect(find.byType(AdminDashboardScreen), findsNothing);
    expect(buttonColor('Use demo admin'), buttonColor('Login'));
    expect(
      DefaultTextStyle.of(tester.element(target)).style.color,
      Colors.white,
    );
    const useLogin = bool.fromEnvironment('TEST_LOGIN');
    final next = useLogin ? find.text('Login') : target;
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.byType(AdminDashboardScreen), findsOneWidget);
  }, skip: !const bool.fromEnvironment('ADMIN_DEMO'));
}
