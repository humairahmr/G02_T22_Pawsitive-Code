import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_bookings_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_result_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  testWidgets(
    'Cash paid above the minimum agrees across both booking views and confirmation',
    (tester) async {
      final admin = BookingStore([]);
      final mine = MyBookingStore(payments: admin, initial: []);
      final repo = StudioRepository(bookings: admin, customerBookings: mine);

      addTearDown(admin.dispose);
      addTearDown(mine.dispose);
      addTearDown(repo.dispose);

      final draft = BookingDraft(
        ref: 'CASH-103',
        package: samplePackages.first.copyWith(price: 1200),
        when: DateTime(2035, 3, 20, 10),
      );

      mine.create(draft, PaymentMethod.cash);

      Future<void> show(Widget page) async {
        await tester.pumpWidget(MaterialApp(home: page));
        await tester.pumpAndSettle();
      }

      await show(
        CustomerBookingResultScreen(bookingRef: draft.ref, store: mine),
      );

      expect(find.text('Amount due'), findsOneWidget);
      expect(find.text('RM 600.00'), findsOneWidget);

      await repo.recordManualPayment(
        bookingRef: draft.ref,
        stage: PaymentStage.deposit,
        amount: 800,
        receivedAt: DateTime.now(),
        actor: 'Admin',
      );

      await tester.pumpAndSettle();

      final booking = admin.bookings.single;

      expect(booking.deposit.amount, 600);
      expect(booking.deposit.receivedAmount, 800);
      expect(booking.balance.amount, 400);

      expect(find.text('Amount paid'), findsOneWidget);
      expect(find.text('RM 800.00'), findsOneWidget);
      expect(find.textContaining('RM 400.00'), findsOneWidget);

      await show(
        CustomerBookingDetailScreen(bookingRef: draft.ref, store: mine),
      );

      expect(find.text('RM 800'), findsOneWidget);
      expect(find.text('RM 400'), findsOneWidget);

      await show(AdminBookingsScreen(store: admin));

      expect(find.text('Deposit RM 800'), findsOneWidget);
      expect(find.text('Balance RM 400'), findsOneWidget);
    },
  );
}
