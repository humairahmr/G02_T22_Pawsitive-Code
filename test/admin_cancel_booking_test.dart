import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  testWidgets('Reject changes unpaid cash to Rejected on the admin screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = BookingStore([]);
    final mine = MyBookingStore(payments: store, initial: []);
    addTearDown(mine.dispose);
    mine.create(
      BookingDraft(
        ref: 'cash',
        package: samplePackages.first,
        when: DateTime.now().add(const Duration(days: 30)),
      ),
      PaymentMethod.cash,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AdminBookingDetailScreen(bookingRef: 'cash', store: store),
      ),
    );
    expect(store.byRef('cash')!.deposit.status, PaymentStatus.unpaid);
    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other'));
    await tester.enterText(find.byType(TextField), 'Cash not received');
    await tester.tap(find.widgetWithText(FilledButton, 'Reject deposit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reject payment'));
    await tester.pumpAndSettle();

    expect(store.byRef('cash')!.deposit.status, PaymentStatus.rejected);
    expect(find.text('Rejected'), findsWidgets);
  });

  testWidgets(
    'admin cancels a confirmed booking with a reason the customer can see',
    (tester) async {
      final store = BookingStore([]);
      final mine = MyBookingStore(payments: store, initial: []);
      addTearDown(mine.dispose);
      mine.create(
        BookingDraft(
          ref: 'future',
          package: samplePackages.first,
          when: DateTime.now().add(const Duration(days: 30)),
        ),
        PaymentMethod.cash,
      );
      for (final stage in PaymentStage.values) {
        final p = store.byRef('future')!.paymentFor(stage);
        store.updatePayment(
          p.copyWith(status: PaymentStatus.paid, receivedAmount: p.amount),
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: AdminBookingDetailScreen(bookingRef: 'future', store: store),
        ),
      );
      await tester.tap(find.text('Cancel confirmed booking'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Photographer is sick');
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel booking'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final booking = store.byRef('future')!;
      expect(
        booking.paymentFor(booking.current.stage).status,
        PaymentStatus.cancelled,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CustomerBookingDetailScreen(bookingRef: 'future', store: mine),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Reason: "Photographer is sick"'),
        findsOneWidget,
      );
    },
  );
}
