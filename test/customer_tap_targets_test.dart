import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/theme/app_theme.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_explore_screen.dart';

void main() {
  void checkTarget(Size size, String label) {
    expect(size.width, greaterThan(48), reason: label);
    expect(size.height, greaterThan(48), reason: label);
  }

  testWidgets('All Explore filters exceed 48 dp in both dimensions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.dark, home: const CustomerExploreScreen()),
    );
    await tester.pumpAndSettle();
    for (final label in [
      'ALL',
      'Wedding',
      'Family',
      'Convocation',
      'Portrait',
      'Event',
    ]) {
      final filter = find
          .ancestor(of: find.text(label), matching: find.byType(InkWell))
          .first;
      checkTarget(tester.getSize(filter), label);
    }
  });

  testWidgets('Booking tap areas exceed 48 dp', (tester) async {
    tester.view.physicalSize = const Size(390, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const CustomerBookingScreen(showMapTiles: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsWidgets);
    for (final chip in find.byType(ChoiceChip).evaluate()) {
      checkTarget(
        chip.size!,
        ((chip.widget as ChoiceChip).label as Text).data!,
      );
    }
    for (final label in [
      'Search Sarawak',
      'Ask AI',
      'Zoom in',
      'Zoom out',
      'Previous month',
      'Next month',
    ]) {
      checkTarget(tester.getSize(find.byTooltip(label)), label);
    }
  });
}
