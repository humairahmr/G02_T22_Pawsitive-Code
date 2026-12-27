import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/auth/auth_state.dart';
import 'package:pbs_pawsitivecode/core/router/app_router.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_result_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_legal_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_summary_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  final draft = BookingDraft(
    ref: 'W-41',
    package: samplePackages.first,
    when: DateTime(2035, 3, 20, 10),
  );

  testWidgets(
    'Summary and policy distinguish the cash deposit from the balance',
    (tester) async {
      for (final page in [
        CustomerSummaryScreen(
          package: draft.package,
          when: draft.when,
          onContinue: (_) {},
        ),
        const CustomerLegalScreen(section: LegalSection.studioPolicy),
      ]) {
        await tester.pumpWidget(MaterialApp(home: page));
        await tester.pumpAndSettle();
        expect(find.textContaining('24 hours'), findsWidgets);
        expect(find.textContaining('7 days before'), findsWidgets);
        expect(find.textContaining('Deposit is due 7 days'), findsNothing);
      }
    },
  );

  testWidgets(
    'Cash confirmation uses the saved deadline for each payment stage',
    (tester) async {
      final admin = BookingStore([]);
      final mine = MyBookingStore(payments: admin, initial: []);
      addTearDown(admin.dispose);
      addTearDown(mine.dispose);
      mine.create(draft, PaymentMethod.cash);
      final pending = admin.bookings.single;
      expect(
        pending.depositCashDueAt,
        pending.createdAt!.add(const Duration(hours: 24)),
      );
      Future<void> open(PaymentStage stage) async {
        await tester.pumpWidget(
          MaterialApp(
            home: CustomerBookingResultScreen(
              bookingRef: draft.ref,
              store: mine,
              stage: stage,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('when you arrive'), findsNothing);
      }

      await open(PaymentStage.deposit);
      expect(
        find.textContaining(formatDateTime(pending.depositCashDueAt!)),
        findsOneWidget,
      );
      admin.replaceBooking(
        pending.withPayment(
          pending.deposit.copyWith(
            status: PaymentStatus.paid,
            receivedAmount: draft.deposit,
          ),
        ),
      );
      expect(admin.bookings.single.balanceDueAt, DateTime(2035, 3, 13));
      await open(PaymentStage.deposit);
      expect(find.textContaining('13 Mar 2035'), findsOneWidget);
      await open(PaymentStage.balance);
      expect(find.textContaining('13 Mar 2035'), findsOneWidget);
      expect(find.textContaining('24 hours'), findsNothing);
    },
  );

  testWidgets(
    'Balance checkout shows the saved due date instead of the deposit window',
    (tester) async {
      final mine = studioRepository.customerBookings;
      final email = 'deadline@example.com';
      studioRepository.customerSession.updateFromAuth(
        email: email,
        name: 'Customer',
        phone: '',
        isSignUp: false,
      );
      final auth = AuthState(bindFirebase: false)..signInAs(AuthRole.customer);
      addTearDown(auth.signOut);
      mine.create(draft, PaymentMethod.cash, customerEmailOverride: email);
      addTearDown(() => mine.remove(draft.ref));
      final booking = mine.payments.byRef(draft.ref)!;
      mine.payments.replaceBooking(
        booking.withPayment(
          booking.deposit.copyWith(
            status: PaymentStatus.paid,
            receivedAmount: draft.deposit,
          ),
        ),
      );
      final router = createAppRouter(
        auth,
        initialLocation: '/customer/bookings/${draft.ref}/balance',
        enableNetworkMapTiles: false,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      expect(find.textContaining('13 Mar 2035'), findsWidgets);
      expect(find.textContaining('24 hour'), findsNothing);
      expect(find.textContaining('24 hrs'), findsNothing);
    },
  );
}
