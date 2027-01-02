import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/auth/auth_state.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_payment_sheets.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  final cash = sampleAdminBookings.firstWhere((b) => b.customerName == 'Siti');
  final paid = sampleAdminBookings.firstWhere(
    (b) => b.customerName == 'Dayang',
  );
  tearDown(() => authState.signOut());

  testWidgets('cash confirmation identifies the signed-in staff member', (
    tester,
  ) async {
    authState.signInAs(AuthRole.admin, uid: 'staff-one');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReviewCashSheet(
                context,
                payment: cash.deposit,
                booking: cash,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('staff-one'), findsOneWidget);
  });

  test(
    'identity survives account switches and booking serialization',
    () async {
      final store = BookingStore([cash, paid]);
      final mine = MyBookingStore(payments: store, initial: []);
      final repo = StudioRepository(bookings: store, customerBookings: mine);
      addTearDown(mine.dispose);
      addTearDown(repo.dispose);
      authState.signInAs(AuthRole.admin, uid: 'staff-one');
      final before = DateTime.now().toUtc();
      await repo.recordManualPayment(
        bookingRef: cash.ref,
        stage: PaymentStage.deposit,
        amount: 400,
        receivedAt: DateTime(2020),
      );
      authState.signInAs(AuthRole.admin, uid: 'staff-two');
      await repo.sendPaymentReminder(cash.ref);
      store.completeBooking(paid.ref, DateTime(2030));
      expect(store.byRef(paid.ref)!.history.last.actorUid, 'staff-two');
      final restored = StudioRepository.bookingFromJson(
        StudioRepository.bookingToJson(store.byRef(cash.ref)!),
      );
      final entries = restored.history;
      final payment = entries[entries.length - 2];
      expect(payment.actorUid, 'staff-one');
      expect(payment.actor, contains('staff-one'));
      expect(payment.timestamp.isBefore(before), isFalse);
      expect(entries.last.actorUid, 'staff-two');
    },
  );

  test(
    'customer and automated cancellations do not claim the active admin',
    () {
      for (final actor in ['System', 'Customer']) {
        final store = BookingStore([cash]);
        final mine = MyBookingStore(payments: store, initial: []);
        final repo = StudioRepository(bookings: store, customerBookings: mine);
        addTearDown(mine.dispose);
        addTearDown(repo.dispose);
        authState.signInAs(AuthRole.admin, uid: 'staff-one');
        repo.cancelBooking(cash.ref, actor: actor);
        final entry = store.byRef(cash.ref)!.history.last;
        expect(entry.actor, actor);
        expect(entry.actorUid, isNull);
      }
      expect(BookingHistoryEntry.fromJson({'actor': 'Admin'}).actorUid, isNull);
    },
  );
}
