import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/ai/gemini_day_finder.dart';
import 'package:pbs_pawsitivecode/core/domain/ai_day_finder.dart';
import 'package:pbs_pawsitivecode/core/domain/validators.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

/// Paid one-hour bookings covering [hours] hours from [start].
void _book(StudioRepository repo, String ref, DateTime start, int hours) {
  for (var h = 0; h < hours; h++) {
    _bookHour(repo, '$ref-$h', start.add(Duration(hours: h)));
  }
}

void _bookHour(StudioRepository repo, String ref, DateTime start) {
  PaymentReview pay(PaymentStage stage) => PaymentReview(
    bookingRef: ref,
    customerName: 'Test',
    email: 't@example.com',
    method: PaymentMethod.qrCode,
    stage: stage,
    amount: 500,
    status: PaymentStatus.paid,
  );
  repo.customerBookings.replaceAll([
    ...repo.customerBookings.studioBookings,
    MyBooking(ref: ref, when: start, location: 'Kuching, Sarawak'),
  ]);
  repo.bookings.replaceAll([
    ...repo.bookings.bookings,
    AdminBooking(
      ref: ref,
      sessionAt: start,
      customerName: 'Test',
      // Not a studio package, so the booking lasts one hour.
      packageName: 'Test session',
      total: 1000,
      dateLabel: '',
      sortKey: 1,
      dueKey: 1,
      balanceDue: '',
      deposit: pay(PaymentStage.deposit),
      balance: pay(PaymentStage.balance),
    ),
  ]);
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

void main() {
  // QA-34 (#93): a fixture with a fully booked morning and a package that
  // only fits on some days.
  // The first bookable day is a week ahead (2027-01-03), before both fixture days.
  final today = DateTime(2026, 12, 27);
  final fullDay = DateTime(2027, 1, 5); // Tuesday, booked 9 AM to 6 PM
  final shortGapDay = DateTime(2027, 1, 6); // Wednesday, booked from 11 AM

  late StudioRepository repo;
  late DeterministicAiDayFinder finder;

  setUp(() {
    repo = StudioRepository();
    repo.customerBookings.replaceAll(const []);
    repo.bookings.replaceAll(const []);
    _book(repo, 'FULL', DateTime(2027, 1, 5, 9), 9);
    _book(repo, 'GAP', DateTime(2027, 1, 6, 11), 1);
    finder = DeterministicAiDayFinder(
      scheduleRepository: repo,
      bookingRepository: repo,
    );
  });

  List<DateTime> days(Duration duration) => [
    for (final d in finder.suggestDays(
      sessionType: 'Wedding',
      timeOfDay: 'Morning',
      fromDate: today,
      duration: duration,
      limit: 10,
    ))
      d.date,
  ];

  test('a fully booked day is never suggested', () {
    expect(days(const Duration(hours: 1)), isNot(contains(fullDay)));
  });

  test('the package length decides which days fit', () {
    // 9 to 10 AM fits before the 11 AM booking; 9 AM to 12 PM does not.
    expect(days(const Duration(hours: 1)), contains(shortGapDay));
    expect(days(const Duration(hours: 3)), isNot(contains(shortGapDay)));
  });

  test('the prompt has the bookings, package and rules, and only open days', () async {
    String? prompt;
    final result =
        await GeminiDayFinder(
          fallback: finder,
          callGemini: (p) async {
            prompt = p;
            // Gemini tries to pick the fully booked day.
            return '{"picks":[{"date":"${_iso(fullDay)}","timeOfDay":"Morning","reason":"x"}]}';
          },
        ).suggest(
          sessionType: 'Wedding',
          timeOfDay: 'Morning',
          fromDate: today,
          wish: 'this Tuesday morning',
          duration: const Duration(hours: 3),
          bookingsContext: const ['Tue 5 Jan 9:00 AM (Kuching)'],
          packagesContext: const ['Selected: Wedding Classic (3 hrs)'],
          rulesContext: const ['Exclude blocked dates and booked slots.'],
        );

    expect(prompt, contains('Current bookings:\n- Tue 5 Jan 9:00 AM'));
    expect(prompt, contains('Selected: Wedding Classic (3 hrs)'));
    expect(prompt, contains('Studio rules:\n- Exclude blocked dates'));
    final morningLines = prompt!
        .split('\n')
        .where((l) => l.startsWith('- 2027-') && l.contains('Morning'));
    expect(morningLines.join('\n'), isNot(contains(_iso(fullDay))));
    expect(morningLines.join('\n'), isNot(contains(_iso(shortGapDay))));
    // The booked day Gemini picked is thrown away.
    expect(result.usedGemini, isFalse);
    expect(result.days.map((d) => d.date), isNot(contains(fullDay)));
  });

  test('fallback days start at the first bookable date and can be booked', () async {
    // PR #116 review: on 3 Jan the booking screen only accepts 10 Jan onwards.
    final now = DateTime(2027, 1, 3);
    final result =
        await GeminiDayFinder(
          fallback: finder,
          callGemini: (_) async => throw TimeoutException('slow'),
        ).suggest(
          sessionType: 'Wedding',
          timeOfDay: 'Morning',
          fromDate: now,
          wish: 'any weekday morning',
        );

    expect(result.usedGemini, isFalse);
    expect(result.days, isNotEmpty);
    // Before the fix this was 4 Jan. 10 Jan is a Sunday, so 11 Jan is first.
    expect(result.days.first.date.isBefore(DateTime(2027, 1, 10)), isFalse);
    // Selecting any fallback option passes the booking screen's checks.
    for (final option in result.days) {
      expect(
        StudioValidators.validateBookingDate(option.date, now: now),
        isNull,
      );
      final start = DateTime(
        option.date.year,
        option.date.month,
        option.date.day,
        9,
      );
      expect(repo.isSlotAvailable(start, '09:00 AM'), isTrue);
    }
  });
}
