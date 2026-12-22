import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_dashboard_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/dashboard_summary.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  final now = DateTime(2026, 12, 22, 9);
  late BookingStore store;
  late MyBookingStore mine;

  setUp(() {
    store = BookingStore([]);
    mine = MyBookingStore(payments: store, initial: []);
  });
  tearDown(() => mine.dispose());

  AdminBooking book(
    String ref,
    DateTime when, {
    PaymentMethod method = PaymentMethod.cash,
  }) {
    mine.create(
      BookingDraft(ref: ref, package: samplePackages.first, when: when),
      method,
      receiptBytes: method == PaymentMethod.qrCode ? Uint8List(4) : null,
      receiptFileName: method == PaymentMethod.qrCode ? 'r.jpg' : null,
    );
    return store.byRef(ref)!;
  }

  void pay(String ref, PaymentStage stage, DateTime at) {
    final p = store.byRef(ref)!.paymentFor(stage);
    store.updatePayment(
      p.copyWith(
        status: PaymentStatus.paid,
        receivedAmount: p.amount,
        receivedAt: at,
      ),
    );
  }

  test('counts bookings, payments to review and this month\'s revenue', () {
    // Paid in full this month, session today at 2 PM.
    final today = book('A', DateTime(2026, 12, 22, 14));
    pay('A', PaymentStage.deposit, DateTime(2026, 12, 5));
    pay('A', PaymentStage.balance, DateTime(2026, 12, 20));
    // Deposit paid last month: not this month's revenue.
    book('B', DateTime(2027, 1, 10));
    pay('B', PaymentStage.deposit, DateTime(2026, 11, 28));
    // QR receipt waiting for review.
    book('C', DateTime(2027, 1, 12), method: PaymentMethod.qrCode);
    // Unpaid cash, session today at 9 AM.
    book('D', DateTime(2026, 12, 22, 9));
    // Cancelled.
    final e = book('E', DateTime(2027, 2, 1));
    store.updatePayment(e.deposit.copyWith(status: PaymentStatus.cancelled));

    final s = DashboardSummary.from(store.bookings, now);

    expect(s.monthlyRevenue, today.total);
    expect(s.totalBookings, 4);
    expect(s.confirmed, 1);
    expect(s.pendingRequests, 2); // C (receipt) and D (cash to collect)
    expect(s.paymentsToReview, 1);
    expect(s.cashToCollect, 1); // D
    expect(s.completed, 0);
    expect(s.today.map((t) => t.bookingRef), ['D', 'A']);
  });

  testWidgets('dashboard shows the real numbers and today\'s sessions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    book('A', DateTime(2026, 12, 22, 14));
    pay('A', PaymentStage.deposit, DateTime(2026, 12, 5));
    book('C', DateTime(2027, 1, 12), method: PaymentMethod.qrCode);

    await tester.pumpWidget(
      MaterialApp(
        home: AdminDashboardScreen(
          username: 'Aina',
          bookings: store.bookings,
          now: DateTime(2026, 12, 22, 15),
        ),
      ),
    );

    expect(find.text('Good afternoon, Aina!'), findsOneWidget);
    expect(find.text('1 payment needs review'), findsOneWidget);
    expect(find.text('02:00 PM'), findsOneWidget);
    expect(find.textContaining('RM '), findsWidgets);
  });

  testWidgets('cash deposits to collect get their own alert', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    book('D', DateTime(2027, 1, 12));
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminDashboardScreen(
          bookings: store.bookings,
          now: now,
          onCashToCollectTap: () => tapped = true,
        ),
      ),
    );

    expect(find.text('1 cash deposit not collected yet'), findsOneWidget);
    await tester.tap(find.text('Cash to collect'));
    expect(tapped, isTrue);
  });
}
