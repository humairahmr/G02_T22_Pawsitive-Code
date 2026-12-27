import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_working_hours_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_home_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

AdminBooking _booking(String ref, PaymentStatus status) {
  PaymentReview payment(PaymentStage stage) => PaymentReview(
    bookingRef: ref,
    customerName: 'Customer',
    email: 'customer@example.com',
    method: PaymentMethod.cash,
    stage: stage,
    amount: 100,
    status: status,
  );

  return AdminBooking(
    ref: ref,
    customerName: 'Customer',
    packageName: 'Portrait',
    total: 200,
    dateLabel: '1 Dec 2026',
    sortKey: 1,
    dueKey: 20261124,
    balanceDue: '24 Nov',
    deposit: payment(PaymentStage.deposit),
    balance: payment(PaymentStage.balance),
  );
}

void main() {
  test(
    'BR-06 isolates bookings and drafts across sign-out and account switches',
    () async {
      SharedPreferences.setMockInitialValues({});
      final session = CustomerSession();
      final payments = BookingStore([]);
      final mine = MyBookingStore(payments: payments);
      final repo = StudioRepository(
        bookings: payments,
        customerBookings: mine,
        customerSession: session,
        initialSchedule: [],
        blockedDays: [],
      );
      addTearDown(mine.dispose);
      addTearDown(repo.dispose);
      await repo.load();
      void login(String email) {
        session.updateFromAuth(
          email: email,
          name: 'Test',
          phone: '',
          isSignUp: false,
        );
        session.isAuthenticated = true;
      }

      final day = DateTime.now().add(const Duration(days: 30));
      BookingDraft draft(String ref, int hour) => BookingDraft(
        ref: ref,
        package: samplePackages.first,
        when: DateTime(day.year, day.month, day.day, hour),
      );
      login('a@example.com');
      mine.create(
        draft('A', 9),
        PaymentMethod.cash,
        customerEmailOverride: session.loginEmail,
      );
      repo.setActiveBookingDraft(draft('unfinished', 11));
      expect(mine.upcoming.single.ref, 'A');
      repo.signOutAll();
      expect(repo.activeBookingDraft, isNull);
      expect(mine.bookings, isEmpty);
      login('b@example.com');
      expect(mine.upcoming, isEmpty);
      expect(mine.on(day), isEmpty);
      expect(mine.byRef('A'), isNull);
      expect(mine.paymentsOf('A'), isNull);
      expect(repo.activeBookingDraft, isNull);
      expect(repo.bookingsOnDate(day).single.ref, 'A');
      mine.create(
        draft('B', 15),
        PaymentMethod.cash,
        customerEmailOverride: session.loginEmail,
      );
      repo.setActiveBookingDraft(draft('other', 16));
      session.updateProfile(email: 'a@example.com', name: 'Test', phone: '');
      expect(mine.bookings.single.ref, 'B');
      login('A@example.com');
      expect(repo.activeBookingDraft, isNull);
      expect(mine.upcoming.single.ref, 'A');
      expect(mine.paymentsOf('B'), isNull);
      expect(mine.paymentsOf('A'), isNotNull);
      repo.signOutAll();
      await repo.flush();

      final restoredPayments = BookingStore([]);
      final restored = MyBookingStore(payments: restoredPayments);
      final nextSession = CustomerSession();
      final reopened = StudioRepository(
        bookings: restoredPayments,
        customerBookings: restored,
        customerSession: nextSession,
      );
      addTearDown(restored.dispose);
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(restored.bookings, isEmpty);
      nextSession.updateFromAuth(
        email: 'a@example.com',
        name: 'Test',
        phone: '',
        isSignUp: false,
      );
      nextSession.isAuthenticated = true;
      expect(restored.upcoming.single.ref, 'A');
      expect(restored.paymentsOf('B'), isNull);
      expect(reopened.activeBookingDraft, isNull);

      nextSession.authenticateUid('first');
      restored.create(
        draft('uid-booking', 17),
        PaymentMethod.cash,
        customerEmailOverride: 'a@example.com',
        customerUid: 'first',
      );
      expect(restored.bookings.single.ref, 'uid-booking');
      nextSession.authenticateUid('second');
      nextSession.updateFromAuth(
        email: 'a@example.com',
        name: 'Test',
        phone: '',
        isSignUp: false,
      );
      expect(restored.bookings, isEmpty);
      expect(restored.paymentsOf('uid-booking'), isNull);
      await reopened.flush();
    },
  );

  test(
    'admin can reject an unpaid cash deposit and record the reason',
    () async {
      final booking = _booking('cash-1', PaymentStatus.unpaid);
      final payments = BookingStore([booking]);
      final repository = StudioRepository(
        bookings: payments,
        packages: PackageStore([]),
        customerBookings: MyBookingStore(payments: payments, initial: []),
        initialSchedule: [],
        blockedDays: [],
        promotions: [],
      );
      addTearDown(repository.dispose);

      await repository.transitionPaymentStatus(
        bookingRef: booking.ref,
        stage: PaymentStage.deposit,
        nextStatus: PaymentStatus.rejected,
        actor: 'Admin',
        note: 'Cash not received',
      );
      final updated = payments.byRef(booking.ref)!;
      expect(updated.deposit.status, PaymentStatus.rejected);
      expect(updated.deposit.rejectionNote, 'Cash not received');
      expect(updated.balance.status, PaymentStatus.unpaid);
    },
  );

  test('booking history includes only past shoots and cancellations', () {
    final now = DateTime(2026, 12, 1, 12);
    final records = [
      (
        ref: 'past-confirmed',
        when: now.subtract(const Duration(days: 2)),
        status: PaymentStatus.paid,
      ),
      (
        ref: 'past-rejected',
        when: now.subtract(const Duration(days: 1)),
        status: PaymentStatus.rejected,
      ),
      (
        ref: 'future-cancelled',
        when: now.add(const Duration(days: 3)),
        status: PaymentStatus.cancelled,
      ),
      (
        ref: 'future-pending',
        when: now.add(const Duration(days: 1)),
        status: PaymentStatus.pendingVerification,
      ),
      (
        ref: 'future-confirmed',
        when: now.add(const Duration(days: 2)),
        status: PaymentStatus.paid,
      ),
    ];
    final payments = BookingStore([
      for (final record in records) _booking(record.ref, record.status),
    ]);
    final store = MyBookingStore(
      payments: payments,
      initial: [
        for (final record in records)
          MyBooking(ref: record.ref, when: record.when),
      ],
    );

    expect(store.historyAt(now).map((booking) => booking.ref).toList(), [
      'future-cancelled',
      'past-rejected',
      'past-confirmed',
    ]);

    store.dispose();
  });

  test(
    'shared repository frees rejected and cancelled booking dates',
    () async {
      final when = DateTime(2026, 12, 12, 17);
      final booking = _booking('booking-1', PaymentStatus.pendingVerification);
      final payments = BookingStore([booking]);
      final customerBookings = MyBookingStore(
        payments: payments,
        initial: [MyBooking(ref: booking.ref, when: when)],
      );
      final repository = StudioRepository(
        bookings: payments,
        packages: PackageStore([]),
        customerBookings: customerBookings,
        initialSchedule: [],
        blockedDays: [],
        promotions: [],
      );

      var notifications = 0;
      repository.addListener(() => notifications++);
      expect(repository.isBusy(when), isTrue);
      expect(repository.scheduleEntries, hasLength(1));

      repository.setBookingStatus(booking.ref, PaymentStatus.rejected);
      expect(repository.isBusy(when), isFalse);
      expect(repository.scheduleEntries, isEmpty);

      repository.setBookingStatus(
        booking.ref,
        PaymentStatus.pendingVerification,
      );
      expect(
        () => repository.setBookingStatus(booking.ref, PaymentStatus.paid),
        throwsA(isA<DomainRuleException>()),
      );
      await repository.recordManualPayment(
        bookingRef: booking.ref,
        stage: PaymentStage.deposit,
        amount: booking.deposit.amount,
        receivedAt: when,
        actor: 'Admin',
      );
      expect(repository.isBusy(when), isTrue);
      repository.cancelBooking(booking.ref);
      expect(repository.isBusy(when), isFalse);
      expect(notifications, greaterThanOrEqualTo(3));

      repository.dispose();
      customerBookings.dispose();
    },
  );

  test('promotion and schedule availability changes notify listeners', () {
    final payments = BookingStore([]);
    final customerBookings = MyBookingStore(payments: payments, initial: []);
    final repository = StudioRepository(
      bookings: payments,
      packages: PackageStore([]),
      customerBookings: customerBookings,
      initialSchedule: [],
      blockedDays: [],
      busyDays: [],
      promotions: [],
    );
    var notifications = 0;
    repository.addListener(() => notifications++);

    final date = DateTime(2026, 12, 20, 10);
    repository.setBlockedDay(date, true);
    repository.setBusyDay(date, true);
    repository.addPromotion(
      const StudioPromotion(
        id: 'offer',
        title: 'Winter offer',
        icon: Icons.camera_alt,
        startColor: Colors.blue,
        offer: '10% off',
      ),
    );

    expect(repository.isUnavailable(date), isTrue);
    expect(repository.promotions.single.offer, '10% off');
    expect(notifications, 3);

    repository.dispose();
    customerBookings.dispose();
  });

  test(
    'repository persists bookings, blockouts, promotions, and profile',
    () async {
      SharedPreferences.setMockInitialValues({});
      final booking = _booking(
        'saved-booking',
        PaymentStatus.pendingVerification,
      );
      final date = DateTime(2026, 12, 12, 10);
      final payments = BookingStore([booking]);
      final customerBookings = MyBookingStore(
        payments: payments,
        initial: [
          MyBooking(
            ref: booking.ref,
            when: date,
            location: 'Bintulu Waterfront',
            locationLatitude: 3.171324,
            locationLongitude: 113.041857,
          ),
        ],
      );
      final session = CustomerSession();
      session.isAuthenticated = true;
      session.updateProfile(
        name: 'Customer',
        email: 'customer@example.com',
        phone: '+60123456789',
      );
      final repository = StudioRepository(
        bookings: payments,
        packages: PackageStore([
          samplePackages.first.copyWith(name: 'Portrait', visible: false),
        ]),
        customerBookings: customerBookings,
        customerSession: session,
        initialSchedule: [],
        blockedDays: [],
        busyDays: [],
        promotions: [],
      );

      await repository.load();
      repository.setBlockedDay(date, true);
      repository.setBusyDay(date.add(const Duration(days: 1)), true);
      repository.addPromotion(
        const StudioPromotion(
          id: 'persisted',
          title: 'Saved offer',
          icon: Icons.camera_alt,
          startColor: Colors.blue,
          offer: '20% off',
        ),
      );
      await repository.flush();
      repository.dispose();
      customerBookings.dispose();

      final restoredPayments = BookingStore([]);
      final restoredBookings = MyBookingStore(
        payments: restoredPayments,
        initial: [],
      );
      final restoredSession = CustomerSession();
      final restoredRepository = StudioRepository(
        bookings: restoredPayments,
        packages: PackageStore([]),
        customerBookings: restoredBookings,
        customerSession: restoredSession,
        initialSchedule: [],
        blockedDays: [],
        busyDays: [],
        promotions: [],
      );
      await restoredRepository.load();

      expect(
        restoredPayments.byRef('saved-booking')?.deposit.status,
        PaymentStatus.pendingVerification,
      );
      expect(restoredBookings.byRef('saved-booking'), isNull);
      final restored = restoredBookings.studioBookingByRef('saved-booking')!;
      expect(restored.when, date);
      expect(restored.location, 'Bintulu Waterfront');
      expect(restored.locationLatitude, 3.171324);
      expect(restored.locationLongitude, 113.041857);
      expect(restoredRepository.isBlocked(date), isTrue);
      expect(
        restoredRepository.isBusy(date.add(const Duration(days: 1))),
        isTrue,
      );
      expect(restoredRepository.promotions.single.offer, '20% off');
      expect(restoredRepository.packages.packages.single.visible, isFalse);
      expect(restoredSession.currentUser?.email, 'customer@example.com');
      expect(restoredSession.isAuthenticated, isFalse);

      restoredRepository.dispose();
      restoredBookings.dispose();
    },
  );

  test('a booked town and map pin are unchanged after reload', () async {
    SharedPreferences.setMockInitialValues({});

    StudioRepository openRepository() {
      final payments = BookingStore([]);
      final mine = MyBookingStore(payments: payments, initial: []);
      final repository = StudioRepository(
        bookings: payments,
        customerBookings: mine,
        initialSchedule: [],
        blockedDays: [],
        busyDays: [],
      );
      addTearDown(() {
        repository.dispose();
        mine.dispose();
        payments.dispose();
      });
      return repository;
    }

    final repository = openRepository();
    await repository.load();
    final draft = BookingDraft(
      ref: 'BR-09-town',
      package: samplePackages.first,
      when: DateTime(2027, 3, 5, 10),
      location: 'Kuching, Sarawak',
      locationLatitude: 1.5533,
      locationLongitude: 110.3592,
    );
    final result = await repository.createBookingAtomic(
      draft: draft,
      method: PaymentMethod.cash,
    );
    expect(result.success, isTrue);

    final reopened = openRepository();
    await reopened.load();
    final booking = reopened.customerBookings.studioBookingByRef(draft.ref)!;
    expect(booking.location, draft.location);
    expect(booking.locationLatitude, draft.locationLatitude);
    expect(booking.locationLongitude, draft.locationLongitude);
  });

  test('slot validation prevents overlap and reservations race', () {
    final bookingDate = DateTime(2026, 12, 12, 10);
    final booking = _booking(
      'occupied-slot',
      PaymentStatus.pendingVerification,
    );
    final payments = BookingStore([booking]);
    final customerBookings = MyBookingStore(
      payments: payments,
      initial: [MyBooking(ref: booking.ref, when: bookingDate)],
    );
    final repository = StudioRepository(
      bookings: payments,
      packages: PackageStore([
        samplePackages.first.copyWith(name: 'Portrait', durationHours: 2),
      ]),
      customerBookings: customerBookings,
      initialSchedule: [],
      blockedDays: [],
      busyDays: [],
      promotions: [],
    );

    expect(
      repository.isSlotAvailable(
        bookingDate,
        timeLabel(bookingDate),
        excludeBookingRef: booking.ref,
      ),
      isTrue,
    );
    expect(repository.isSlotAvailable(bookingDate, '11:00 AM'), isFalse);
    expect(repository.isSlotAvailable(bookingDate, '12:00 PM'), isTrue);
    expect(repository.tryReserveSlot('first', bookingDate, '12:00 PM'), isTrue);
    expect(
      repository.tryReserveSlot('second', bookingDate, '12:00 PM'),
      isFalse,
    );

    repository.setBlockedDay(bookingDate.add(const Duration(days: 1)), true);
    expect(
      repository.isSlotAvailable(
        bookingDate.add(const Duration(days: 1)),
        '10:00 AM',
      ),
      isFalse,
    );

    repository.dispose();
    customerBookings.dispose();
  });

  test('checkout requires the entire session to fit working hours', () async {
    final workingHours = WorkingHoursStore.instance;
    final originalDays = workingHours.days;
    final originalBlocked = workingHours.blockedDates;
    final payments = BookingStore([]);
    final mine = MyBookingStore(payments: payments, initial: []);
    final repository = StudioRepository(
      bookings: payments,
      customerBookings: mine,
      initialSchedule: [],
      blockedDays: [],
      busyDays: [],
    );
    addTearDown(() {
      repository.dispose();
      payments.dispose();
      mine.dispose();
      workingHours.replaceAll(originalDays, originalBlocked);
    });
    final date = DateTime(2027, 3, 5);
    final days = originalDays.toList();
    days[date.weekday - 1] = DaySchedule(
      slots: [
        TimeSlot(start: '09:00 AM', end: '02:00 PM'),
        TimeSlot(start: '04:00 PM', end: '06:00 PM'),
      ],
    );
    repository.updateWorkingHours(days, {});
    final package = samplePackages.first;

    for (final (hour, available) in [(13, false), (17, false), (16, true)]) {
      final when = DateTime(date.year, date.month, date.day, hour);
      expect(
        repository.isSlotAvailable(
          when,
          timeLabel(when),
          duration: package.bookingDuration,
        ),
        available,
      );
      final result = await repository.createBookingAtomic(
        draft: BookingDraft(ref: 'hours-$hour', package: package, when: when),
        method: PaymentMethod.cash,
      );
      expect(result.success, available);
    }
    expect(payments.bookings.single.ref, 'hours-16');
  });

  group('duplicate booking submissions', () {
    final draft = BookingDraft(
      ref: 'duplicate-ref',
      package: samplePackages.first,
      when: DateTime(2026, 12, 14, 10),
    );
    late StudioRepository repository;

    setUp(() {
      final payments = BookingStore([]);
      final customerBookings = MyBookingStore(payments: payments, initial: []);
      final packages = PackageStore([draft.package]);
      repository = StudioRepository(
        bookings: payments,
        customerBookings: customerBookings,
        packages: packages,
        initialSchedule: [],
        blockedDays: [],
        busyDays: [],
      );
      addTearDown(() {
        repository.dispose();
        customerBookings.dispose();
        payments.dispose();
        packages.dispose();
      });
    });

    test('a repeat leaves one customer and one admin record', () async {
      final first = await repository.createBookingAtomic(
        draft: draft,
        method: PaymentMethod.cash,
      );
      expect(first.success, isTrue);

      final repeat = await repository.createBookingAtomic(
        draft: draft,
        method: PaymentMethod.cash,
      );
      expect(repeat.success, isFalse);
      expect(repeat.suggestedAlternatives, isEmpty);
      expect(repository.bookings.bookings.single.ref, draft.ref);
      expect(repository.customerBookings.studioBookings.single.ref, draft.ref);
    });

    test(
      'sync cannot admit a repeat while the first submit awaits a reply',
      () async {
        final reply = Completer<String?>();
        var remoteCalls = 0;
        repository.remoteCreateBooking = (ref, duration) {
          remoteCalls++;
          return reply.future;
        };
        final pending = repository.createBookingAtomic(
          draft: draft,
          method: PaymentMethod.cash,
        );

        // Simulate a sync snapshot received before the new record is confirmed.
        repository.customerBookings.replaceAll([]);
        repository.bookings.replaceAll([]);
        final repeat = repository.createBookingAtomic(
          draft: draft,
          method: PaymentMethod.cash,
        );
        reply.complete('Could not save your booking.');

        expect(
          (await repeat).errorMessage,
          'This booking reference has already been submitted.',
        );
        expect((await pending).success, isFalse);
        expect(remoteCalls, 1);
        expect(repository.bookings.bookings, isEmpty);
        expect(repository.customerBookings.studioBookings, isEmpty);

        repository.remoteCreateBooking = null;
        final retry = await repository.createBookingAtomic(
          draft: draft,
          method: PaymentMethod.cash,
        );
        expect(retry.success, isTrue);
        expect(repository.bookings.bookings.single.ref, draft.ref);
        expect(
          repository.customerBookings.studioBookings.single.ref,
          draft.ref,
        );
      },
    );
  });

  testWidgets('customer promotion banner updates from the shared repository', (
    tester,
  ) async {
    final promotion = studioRepository.promotions.first;
    addTearDown(() => studioRepository.updatePromotion(promotion));

    await tester.pumpWidget(const MaterialApp(home: CustomerHomeScreen()));
    expect(find.text('2027 Wedding Early Bird'), findsOneWidget);

    studioRepository.updatePromotion(
      promotion.copyWith(title: 'Reactive offer', offer: '10% off'),
    );
    await tester.pump();

    expect(find.text('Reactive offer · 10% off'), findsOneWidget);
  });
}
