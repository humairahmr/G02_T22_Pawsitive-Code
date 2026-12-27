import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_result_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_payment_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_widgets.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  const ref = 'BBS-261230-181';
  late BookingStore admin;
  late MyBookingStore mine;

  setUp(() {
    admin = BookingStore([]);
    mine = MyBookingStore(payments: admin, initial: []);
  });
  tearDown(() => mine.dispose());

  Future<void> open(
    WidgetTester tester,
    PaymentMethod method,
    double width, {
    bool reject = true,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    mine.create(
      BookingDraft(
        ref: ref,
        package: samplePackages.first,
        when: DateTime.now().add(const Duration(days: 32)),
        location: 'Pantai Tompok, Miri, Miri Division, Sarawak, Malaysia',
        locationLatitude: 4.28438,
        locationLongitude: 113.94490,
        offerPrice: 480,
      ),
      method,
      receiptBytes: method == PaymentMethod.qrCode
          ? Uint8List.fromList([1, 2])
          : null,
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => CustomerBookingDetailScreen(
            bookingRef: ref,
            store: mine,
            onReupload: () => context.push('/receipt'),
            onSwitchToCash: () => context.push('/cash'),
          ),
        ),
        GoRoute(
          path: '/customer/booking',
          builder: (_, _) => const Text('New booking form'),
        ),
        for (final initialMethod in PaymentMethod.values)
          GoRoute(
            path: initialMethod == PaymentMethod.cash ? '/cash' : '/receipt',
            builder: (context, _) {
              final booking = admin.byRef(ref)!;
              final payment = customerPayment(booking);
              return CustomerPaymentScreen(
                reference: ref,
                amount: payment.amount,
                total: booking.total,
                isBalance: payment.stage == PaymentStage.balance,
                initialMethod: initialMethod,
                completeLabel: 'Confirm payment',
                fallbackLocation: '/',
                pickReceipt: (_) async => SelectedReceiptImage(
                  name: 'replacement.png',
                  bytes: Uint8List.fromList([1, 2, 3]),
                ),
                onComplete: (chosen, {receiptBytes, receiptFileName}) async {
                  mine.submitPayment(
                    ref,
                    payment.stage,
                    chosen,
                    receiptBytes: receiptBytes,
                    receiptFileName: receiptFileName,
                  );
                  if (context.mounted) {
                    context.go('/done');
                  }
                  return null;
                },
              );
            },
          ),
        GoRoute(
          path: '/done',
          builder: (context, _) => CustomerBookingResultScreen(
            bookingRef: ref,
            store: mine,
            onViewBooking: () => context.go('/'),
            onHome: () => context.go('/'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Make new booking'), findsNothing);
    if (!reject) return;
    final b = admin.byRef(ref)!;
    admin.replaceBooking(
      b.withPayment(
        b.deposit.copyWith(
          status: PaymentStatus.rejected,
          rejectionNote: method == PaymentMethod.cash
              ? 'Cash not received'
              : 'Wrong amount',
        ),
        historyEntry: BookingHistoryEntry(
          actor: 'Admin',
          action: 'Deposit rejected',
          timestamp: DateTime.now().add(const Duration(hours: 25)),
          toStatus: PaymentStatus.rejected,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(text),
        text == 'Make new booking' ? -180 : 180,
        scrollable: find.byType(Scrollable).first,
      );
    }
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('QR replacement returns to admin review on the same booking', (
    tester,
  ) async {
    await open(tester, PaymentMethod.qrCode, 320);
    await tap(tester, 'Re-upload receipt');
    expect(find.byType(CustomerPaymentScreen), findsOneWidget);
    expect(
      tester
          .widget<PaymentMethodCards>(find.byType(PaymentMethodCards))
          .selected,
      PaymentMethod.qrCode,
    );
    await tester.scrollUntilVisible(
      find.text('Upload payment receipt'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Upload payment receipt'), findsOneWidget);
    await tap(tester, 'Tap to upload receipt');
    await tap(tester, 'Confirm payment');
    expect(find.byType(CustomerBookingResultScreen), findsOneWidget);
    expect(find.text('Booking submitted'), findsOneWidget);
    expect(find.text('Pending verification'), findsOneWidget);
    final updated = admin.byRef(ref)!.current;
    expect(updated.status, PaymentStatus.pendingVerification);
    expect(updated.receiptFileName, 'replacement.png');
    expect(updated.rejectionNote, isNull);
  });

  for (final width in [320.0, 1280.0]) {
    testWidgets('cash deadline and cancel confirmation at $width', (
      tester,
    ) async {
      await open(tester, PaymentMethod.cash, width, reject: false);
      expect(find.byType(CustomerStatusPill), findsNothing);
      final due = find.textContaining('Due ');
      await tester.scrollUntilVisible(
        due,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Payment due'), findsOneWidget);
      final chip = tester.getRect(find.byType(PaymentChip));
      final date = tester.getRect(due);
      if (width > 600) {
        expect(date.left, greaterThan(chip.right));
        expect(date.center.dy, closeTo(chip.center.dy, 1));
      } else {
        expect(date.top, greaterThan(chip.bottom));
        expect(date.right, lessThanOrEqualTo(width));
      }
      await tap(tester, 'Cancel booking');
      await tap(tester, 'Keep booking');
      expect(admin.byRef(ref)!.current.status, PaymentStatus.unpaid);
      await tap(tester, 'Cancel booking');
      await tap(tester, 'Cancel booking');
      final booking = admin.byRef(ref)!;
      expect(booking.current.status, PaymentStatus.cancelled);
      expect(booking.releasesSlot, isTrue);
      expect(booking.history.last.note, 'Cancelled by customer');
      expect(find.text('Cancel booking'), findsNothing);
      expect(find.text('Payment due'), findsNothing);
      expect(due, findsNothing);
    });

    testWidgets('cash rejection opens a fresh booking at $width', (
      tester,
    ) async {
      await open(tester, PaymentMethod.cash, width);
      expect(find.text('Cash payment overdue'), findsOneWidget);
      expect(find.text('Cancel booking'), findsNothing);
      expect(find.text('Switch to cash'), findsNothing);
      expect(find.text('Re-upload receipt'), findsNothing);
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      String? url;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        url = call.arguments['url'] as String;
        return false;
      });
      await tap(tester, 'View map');
      expect(Uri.parse(url!).queryParameters['query'], '4.28438,113.9449');
      expect(find.text('Copy this location into your map app'), findsOneWidget);
      await tap(tester, 'Close');
      await tap(tester, 'Make new booking');
      expect(find.text('New booking form'), findsOneWidget);
      expect(admin.byRef(ref)!.current.status, PaymentStatus.rejected);
    });

    testWidgets('QR correction and switch to cash at $width', (tester) async {
      await open(tester, PaymentMethod.qrCode, width);
      expect(find.text('Receipt rejected'), findsOneWidget);
      expect(find.text('Wrong amount'), findsOneWidget);
      expect(find.text('Make new booking'), findsNothing);
      await tap(tester, 'Re-upload receipt');
      expect(find.byType(CustomerPaymentScreen), findsOneWidget);
      expect(
        tester
            .widget<PaymentMethodCards>(find.byType(PaymentMethodCards))
            .selected,
        PaymentMethod.qrCode,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tap(tester, 'Switch to cash');
      expect(find.byType(CustomerPaymentScreen), findsOneWidget);
      expect(
        tester
            .widget<PaymentMethodCards>(find.byType(PaymentMethodCards))
            .selected,
        PaymentMethod.cash,
      );
      await tester.scrollUntilVisible(
        find.text('Pay in person within 24 hours'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Pay in person within 24 hours'), findsOneWidget);
      await tap(tester, 'Confirm payment');
      expect(find.byType(CustomerBookingResultScreen), findsOneWidget);
      expect(find.text('Booking reserved'), findsOneWidget);
      expect(find.text('Payment due'), findsOneWidget);
      expect(admin.byRef(ref)!.current.method, PaymentMethod.cash);
      expect(admin.byRef(ref)!.current.status, PaymentStatus.unpaid);
    });
  }

  testWidgets('only an explicit confirmation cancels the QR booking', (
    tester,
  ) async {
    await open(tester, PaymentMethod.qrCode, 390);
    await tap(tester, 'Cancel booking');
    await tap(tester, 'Keep booking');
    expect(admin.byRef(ref)!.current.status, PaymentStatus.rejected);
    await tap(tester, 'Cancel booking');
    await tap(tester, 'Cancel booking');
    expect(admin.byRef(ref)!.current.status, PaymentStatus.cancelled);
  });

  testWidgets(
    'unpaid QR booking shows re-upload and switch to cash payment above cancel',
    (tester) async {
      await open(tester, PaymentMethod.qrCode, 390, reject: false);
      final b = admin.byRef(ref)!;
      admin.replaceBooking(
        b.withPayment(
          b.deposit.copyWith(
            status: PaymentStatus.unpaid,
            rejectionNote: 'Please upload a clearer receipt.',
          ),
          historyEntry: BookingHistoryEntry(
            actor: 'Admin',
            action: 'Requested new deposit receipt',
            timestamp: DateTime.now().add(const Duration(minutes: 5)),
            fromStatus: PaymentStatus.pendingVerification,
            toStatus: PaymentStatus.unpaid,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final reupload = find.text('Re-upload receipt');
      final switchCash = find.text('Switch to cash payment');
      final cancel = find.text('Cancel booking');
      await tester.scrollUntilVisible(
        cancel,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(reupload, findsOneWidget);
      expect(switchCash, findsOneWidget);
      expect(cancel, findsOneWidget);
      expect(
        tester.getTopLeft(reupload).dy,
        lessThan(tester.getTopLeft(switchCash).dy),
      );
      expect(
        tester.getTopLeft(switchCash).dy,
        lessThan(tester.getTopLeft(cancel).dy),
      );

      // Re-upload receipt highlights QR Code and submits to Booking submitted
      await tap(tester, 'Re-upload receipt');
      expect(find.byType(CustomerPaymentScreen), findsOneWidget);
      expect(
        tester
            .widget<PaymentMethodCards>(find.byType(PaymentMethodCards))
            .selected,
        PaymentMethod.qrCode,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      // Switch to cash payment highlights Cash and confirms to Booking reserved
      await tap(tester, 'Switch to cash payment');
      expect(find.byType(CustomerPaymentScreen), findsOneWidget);
      expect(
        tester
            .widget<PaymentMethodCards>(find.byType(PaymentMethodCards))
            .selected,
        PaymentMethod.cash,
      );
      await tap(tester, 'Confirm payment');
      expect(find.byType(CustomerBookingResultScreen), findsOneWidget);
      expect(find.text('Booking reserved'), findsOneWidget);
      expect(find.text('Payment due'), findsOneWidget);
      expect(admin.byRef(ref)!.current.method, PaymentMethod.cash);
      expect(admin.byRef(ref)!.current.status, PaymentStatus.unpaid);
    },
  );
}
