import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/core/domain/validators.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  group('StudioRules', () {
    test('deposit due date is 24h from creation and balance due is shoot minus 7 days', () {
      final created = DateTime(2026, 12, 10, 14, 30);
      expect(StudioRules.depositDueDate(created), DateTime(2026, 12, 11, 14, 30));

      final shoot = DateTime(2026, 12, 20, 14, 30);
      expect(StudioRules.balanceDueDate(shoot), DateTime(2026, 12, 13));
    });

    test('integer sen math avoids floating-point drift and formats RM', () {
      final res = StudioRules.paymentBreakdownSen(basePriceSen: 120050);
      expect(res.dueNowSen, 60025);
      expect(res.balanceSen, 60025);
      expect(StudioRules.formatSen(120000), 'RM 1,200');
      expect(StudioRules.formatSen(60025), 'RM 600.25');
    });

    test('package deposits preserve sen and match checkout currency display', () {
      const expectedDeposits = [
        (price: 651.0, depositSen: 32550, display: 'RM 325.50'),
        (price: 650.0, depositSen: 32500, display: 'RM 325.00'),
        (price: 999.0, depositSen: 49950, display: 'RM 499.50'),
      ];
      for (final entry in expectedDeposits) {
        final breakdown = StudioRules.paymentBreakdown(
          basePrice: entry.price,
        );
        expect(StudioRules.toSen(breakdown.dueNow), entry.depositSen);
        expect(
          StudioRules.toSen(breakdown.dueNow + breakdown.balance),
          StudioRules.toSen(entry.price),
        );
        expect(
          moneyWithCents(breakdown.dueNow),
          entry.display,
        );
      }
    });

    test('UTC and MYT (UTC+8) conversion round-trips', () {
      final local = DateTime(2026, 12, 20, 17, 0);
      final utc = StudioRules.toUtcStorage(local);
      expect(utc.isUtc, isTrue);
      expect(utc.hour, 9);
      final display = StudioRules.toStudioLocal(utc);
      expect(display.hour, 17);
    });

    test('promo forces full payment with zero balance', () {
      final normal = StudioRules.paymentBreakdown(basePrice: 1200);
      expect(normal.requiresFullPayment, isFalse);
      expect(normal.dueNow, 600);
      expect(normal.balance, 600);

      final promo = StudioRules.paymentBreakdown(
        basePrice: 1200,
        offerPrice: 950,
        hasPromo: true,
      );
      expect(promo.requiresFullPayment, isTrue);
      expect(promo.dueNow, 950);
      expect(promo.balance, 0);
    });

    test('status transitions allow valid paths and reject invalid ones', () {
      expect(
        StudioRules.canTransition(
          PaymentStatus.unpaid,
          PaymentStatus.rejected,
          method: PaymentMethod.qrCode,
        ),
        isFalse,
      );
      expect(
        StudioRules.canTransition(
          PaymentStatus.pendingVerification,
          PaymentStatus.paid,
        ),
        isTrue,
      );
      expect(
        StudioRules.canTransition(
          PaymentStatus.pendingVerification,
          PaymentStatus.rejected,
        ),
        isTrue,
      );
      expect(
        StudioRules.canTransition(
          PaymentStatus.pendingVerification,
          PaymentStatus.cancelled,
        ),
        isTrue,
      );
      expect(
        StudioRules.canTransition(
          PaymentStatus.cancelled,
          PaymentStatus.paid,
        ),
        isFalse,
      );
      expect(
        StudioRules.canTransition(
          PaymentStatus.paid,
          PaymentStatus.rejected,
        ),
        isFalse,
      );
      expect(
        () => StudioRules.assertTransition(
          PaymentStatus.cancelled,
          PaymentStatus.paid,
        ),
        throwsA(isA<DomainRuleException>()),
      );
    });

    test('offer start and end window computes scheduled, live, ended', () {
      final launches = DateTime(2026, 12, 10, 9, 0);
      final closes = DateTime(2026, 12, 15, 21, 0);

      expect(
        StudioRules.offerStatusAt(
          launches,
          closes,
          now: DateTime(2026, 12, 10, 8, 59),
        ),
        OfferWindowStatus.scheduled,
      );
      expect(
        StudioRules.offerStatusAt(
          launches,
          closes,
          now: DateTime(2026, 12, 12, 12, 0),
        ),
        OfferWindowStatus.live,
      );
      expect(
        StudioRules.isOfferBookable(
          launches,
          closes,
          now: DateTime(2026, 12, 12, 12, 0),
        ),
        isTrue,
      );
      expect(
        StudioRules.offerStatusAt(
          launches,
          closes,
          now: DateTime(2026, 12, 15, 21, 1),
        ),
        OfferWindowStatus.ended,
      );
      expect(
        StudioRules.isOfferBookable(
          launches,
          closes,
          now: DateTime(2026, 12, 15, 21, 1),
        ),
        isFalse,
      );
    });
  });

  group('StudioValidators', () {
    test('normalizes and validates Malaysian phone numbers', () {
      expect(
        StudioValidators.normalizeMalaysianPhone('012-345 6789'),
        '+60123456789',
      );
      expect(
        StudioValidators.normalizeMalaysianPhone('601123456789'),
        '+601123456789',
      );
      expect(StudioValidators.validatePhone('0123456789'), isNull);
      expect(StudioValidators.validatePhone('12345'), isNotNull);
    });

    test('validates email and price rules', () {
      expect(StudioValidators.validateEmail('aisha@example.com'), isNull);
      expect(StudioValidators.validateEmail('bad-email'), isNotNull);

      expect(StudioValidators.validatePrice('1200'), isNull);
      expect(StudioValidators.validatePrice('0'), isNotNull);
      expect(StudioValidators.validatePrice('-50'), isNotNull);
      expect(
        StudioValidators.validatePrice('1200', mustBeLessThan: 1000),
        isNotNull,
      );
      expect(
        StudioValidators.validatePrice('800', mustBeLessThan: 1000),
        isNull,
      );
    });

    test('validates receipt file magic bytes and max 5 MB size', () {
      final validJpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00]);
      final validPng = Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
      ]);
      final validPdf = Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]);
      final fakeExe = Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00]);
      final oversized = Uint8List(StudioValidators.maxReceiptBytes + 1)
        ..[0] = 0xFF
        ..[1] = 0xD8
        ..[2] = 0xFF;

      expect(StudioValidators.validateReceiptBytes(validJpg).isValid, isTrue);
      expect(StudioValidators.validateReceiptBytes(validPng).isValid, isTrue);
      expect(StudioValidators.validateReceiptBytes(validPdf).isValid, isTrue);
      expect(StudioValidators.validateReceiptBytes(fakeExe).isValid, isFalse);
      expect(
        StudioValidators.validateReceiptBytes(fakeExe).errorMessage,
        'Accepted payment receipt formats: PDF, PNG and JPG/JPEG.',
      );
      expect(StudioValidators.validateReceiptBytes(oversized).isValid, isFalse);
    });
  });

  group('Atomic booking and status machine in StudioRepository', () {
    test('blocks double booking and suggests nearest alternatives', () async {
      SharedPreferences.setMockInitialValues({});
      final bookings = BookingStore([]);
      final myBookings = MyBookingStore(payments: bookings, initial: []);
      final repo = StudioRepository(
        bookings: bookings,
        packages: PackageStore(samplePackages),
        customerBookings: myBookings,
        initialSchedule: [],
        blockedDays: [],
        busyDays: [],
      );
      await repo.load();

      final slot = DateTime(2026, 12, 14, 10, 0);
      final pkg = samplePackages.first;
      final first = await repo.createBookingAtomic(
        draft: BookingDraft(ref: 'REF-1', package: pkg, when: slot),
        method: PaymentMethod.cash,
      );
      expect(first.success, isTrue);

      final second = await repo.createBookingAtomic(
        draft: BookingDraft(ref: 'REF-2', package: pkg, when: slot),
        method: PaymentMethod.cash,
      );
      expect(second.success, isFalse);
      expect(second.errorMessage, 'That time was just taken.');
      expect(second.suggestedAlternatives, isNotEmpty);

      repo.dispose();
      myBookings.dispose();
    });
  });
}
