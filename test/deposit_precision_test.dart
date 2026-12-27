import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_payment_sheets.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_payment_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_summary_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  const package = StudioPackage(
    id: 'test-651',
    name: 'Wedding',
    price: 651,
    category: PackageCategory.wedding,
    durationHours: 2,
    description: '',
    included: [],
    visible: true,
  );
  final shoot = DateTime(2035, 3, 20, 10);
  testWidgets(
    'RM651 stays exact from summary to QR, cash instructions and saved record',
    (tester) async {
      final payments = BookingStore([]);
      final mine = MyBookingStore(initial: [], payments: payments);
      addTearDown(payments.dispose);
      addTearDown(mine.dispose);
      late BookingDraft draft;
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerSummaryScreen(
            package: package,
            when: shoot,
            store: mine,
            onContinue: (value) => draft = value,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('RM 325.50'), findsWidgets);
      await tester.tap(find.text('Continue to payment'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerPaymentScreen(
            reference: draft.ref,
            amount: draft.deposit,
            total: draft.total,
            firstStepLabel: 'Booking',
            onComplete: (method, {receiptBytes, receiptFileName}) => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('RM 325.50'), findsOneWidget);
      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Bring RM 325.50'), findsOneWidget);
      expect(find.textContaining('RM 326'), findsNothing);
      mine.create(draft, PaymentMethod.cash);
      final saved = payments.bookings.single;
      expect(StudioRules.toSen(saved.deposit.amount), 32550);
      expect(StudioRules.toSen(saved.balance.amount), 32550);
      expect(
        StudioRules.toSen(saved.deposit.amount) +
            StudioRules.toSen(saved.balance.amount),
        65100,
      );
    },
  );

  testWidgets('Admin QR approval matches the deposit in sen', (tester) async {
    const payment = PaymentReview(
      bookingRef: 'QR-48',
      customerName: 'Test',
      email: 'test@example.com',
      method: PaymentMethod.qrCode,
      amount: 325.5,
      status: PaymentStatus.pendingVerification,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showApprovePaymentSheet(context, payment: payment),
              child: const Text('Check QR'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check QR'));
    await tester.pumpAndSettle();
    expect(find.text('Amount matches RM 325.50'), findsOneWidget);
    expect(find.textContaining('Deposit RM 325.50'), findsOneWidget);
    expect(find.textContaining('RM 326'), findsNothing);
  });
  test('Shared payment formatting preserves sen without adding zeros to whole amounts', () {
    expect(formatRm(1200), 'RM 1,200');
    expect(formatRm(1200.05), 'RM 1,200.05');
    expect(formatRm(325.5), 'RM 325.50');
    expect(moneyWithCents(1200), 'RM 1,200.00');
    expect(moneyWithCents(1.999), 'RM 2.00');
  });
}
