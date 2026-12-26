import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_calendar_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

void main() {
  testWidgets(
    'QA-23: admin completion updates Calendar and survives reopening History and Details',
    (tester) async {
      const ref = 'BBS-261201-001';
      final when = DateTime.now().subtract(const Duration(days: 2));
      final store = studioRepository.customerBookings;
      final previous = store.bookings;
      final payments = store.payments.bookings;
      final session = CustomerSession.instance;
      final wasSignedIn = session.isAuthenticated;
      final db = FakeFirebaseFirestore();
      addTearDown(() {
        store.payments.replaceAll(payments);
        store.replaceAll(previous);
        session.isAuthenticated = wasSignedIn;
      });
      session.updateFromAuth(
        email: 'customer@example.com',
        name: 'Customer',
        phone: '',
        isSignUp: false,
      );
      session.isAuthenticated = true;
      store.payments.replaceAll([
        _booking(
          ref: ref,
          sessionAt: when,
          depositStatus: PaymentStatus.paid,
          balanceStatus: PaymentStatus.paid,
        ),
      ]);
      store.replaceAll([MyBooking(ref: ref, when: when)]);
      Future<void> open(Widget screen) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
      }

      void expectCompleted() {
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('Confirmed'), findsNothing);
      }

      Widget calendar() => CustomerCalendarScreen(
        initialDate: when,
        store: store,
        blockedDays: const {},
      );
      await open(calendar());
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
      store.payments.completeBooking(ref, DateTime.now());
      await tester.pumpAndSettle();
      expectCompleted();
      await open(calendar());
      expectCompleted();
      await open(CustomerProfileScreen(firestore: db));
      await tester.scrollUntilVisible(find.text('Write review'), 250);
      expectCompleted();
      await open(
        CustomerBookingDetailScreen(
          bookingRef: ref,
          store: store,
          firestore: db,
        ),
      );
      expectCompleted();
    },
  );

  testWidgets('only admin completion unlocks one review per booking', (
    tester,
  ) async {
    const ref = 'BBS-261201-001';
    final db = FakeFirebaseFirestore();
    final store = _storeFor(
      _booking(
        ref: ref,
        depositStatus: PaymentStatus.paid,
        balanceStatus: PaymentStatus.paid,
      ),
    );
    Widget screen() => MaterialApp(
      home: CustomerBookingDetailScreen(
        bookingRef: ref,
        store: store,
        firestore: db,
      ),
    );
    await tester.pumpWidget(screen());
    expect(find.text('Confirmed'), findsWidgets);
    expect(find.text('Completed'), findsNothing);
    expect(find.text('Leave feedback'), findsNothing);
    store.payments.completeBooking(ref, DateTime(2027));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    await tester.ensureVisible(find.text('Leave feedback'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave feedback'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('4 stars'));
    await tester.enterText(find.byType(TextField), 'Great session');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    final review = (await db.collection('reviews').get()).docs.single;
    expect(review.id, ref);
    expect(review['packageId'], 'wedding-classic');
    expect(review['rating'], 4);
    expect(review['review'], 'Great session');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text('Feedback submitted'), findsOneWidget);
    expect(find.text('Leave feedback'), findsNothing);
  });
}

AdminBooking _booking({
  required String ref,
  required PaymentStatus depositStatus,
  required PaymentStatus balanceStatus,
  DateTime? sessionAt,
  bool fullPayment = false,
  Uint8List? receiptBytes,
  String? receiptFileName,
  String? receiptStoragePath,
}) => AdminBooking(
  ref: ref,
  sessionAt: sessionAt,
  customerName: 'Customer',
  packageName: 'Wedding Classic',
  total: 200,
  dateLabel: '1 Dec 2026',
  sortKey: 1,
  dueKey: 20261124,
  balanceDue: '24 Nov',
  requiresFullPayment: fullPayment,
  deposit: PaymentReview(
    bookingRef: ref,
    customerName: 'Customer',
    email: 'customer@example.com',
    method: PaymentMethod.qrCode,
    amount: fullPayment ? 200 : 100,
    status: depositStatus,
    receiptFileName: receiptFileName,
    receiptBytes: receiptBytes,
    receiptStoragePath: receiptStoragePath,
  ),
  balance: PaymentReview(
    bookingRef: ref,
    customerName: 'Customer',
    email: 'customer@example.com',
    method: PaymentMethod.cash,
    stage: PaymentStage.balance,
    amount: fullPayment ? 0 : 100,
    status: balanceStatus,
  ),
);

MyBookingStore _storeFor(AdminBooking booking) {
  final payments = BookingStore([booking]);
  return MyBookingStore(
    payments: payments,
    initial: [MyBooking(ref: booking.ref, when: DateTime(2026, 12, 1, 10))],
  );
}
