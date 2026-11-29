import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  testWidgets('booking details opens the uploaded receipt image', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ref = 'BBS-261201-001';
    final receiptBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2kAAAAASUVORK5CYII=',
    );
    final payments = BookingStore([
      AdminBooking(
        ref: ref,
        customerName: 'Customer',
        packageName: 'Portrait Session',
        total: 200,
        dateLabel: '1 Dec 2026',
        sortKey: 1,
        dueKey: 20261124,
        balanceDue: '24 Nov',
        deposit: PaymentReview(
          bookingRef: ref,
          customerName: 'Customer',
          email: 'customer@example.com',
          method: PaymentMethod.qrCode,
          amount: 100,
          status: PaymentStatus.pendingVerification,
          receiptUploadedAt: DateTime(2026, 11, 29, 12),
          receiptFileName: 'receipt.png',
          receiptBytes: receiptBytes,
        ),
        balance: PaymentReview(
          bookingRef: ref,
          customerName: 'Customer',
          email: 'customer@example.com',
          method: PaymentMethod.cash,
          stage: PaymentStage.balance,
          amount: 100,
          status: PaymentStatus.unpaid,
        ),
      ),
    ]);
    final store = MyBookingStore(
      payments: payments,
      initial: [MyBooking(ref: ref, when: DateTime(2026, 12, 1, 10))],
    );
    addTearDown(store.dispose);
    addTearDown(payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(bookingRef: ref, store: store),
      ),
    );
    final listScrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      ),
    );
    listScrollable.position.jumpTo(listScrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(find.text('receipt.png'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
  });
}
