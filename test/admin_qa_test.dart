import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/auth/auth_state.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/core/router/app_router.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_bookings_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_package_edit.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_payment_sheets.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_schedule_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_working_hours_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_payment_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final cash = sampleAdminBookings.firstWhere((b) => b.customerName == 'Siti');
  final paid = sampleAdminBookings.firstWhere(
    (b) => b.customerName == 'Dayang',
  );
  final error = throwsA(isA<DomainRuleException>());

  void seedStudioBookings() {
    final bookings = studioRepository.bookings;
    final customerPayments = studioRepository.customerBookings.payments;
    final originalBookings = bookings.bookings;
    final originalCustomerPayments = customerPayments.bookings;
    addTearDown(() {
      bookings.replaceAll(originalBookings);
      if (!identical(customerPayments, bookings)) {
        customerPayments.replaceAll(originalCustomerPayments);
      }
    });
    bookings.replaceAll(sampleAdminBookings);
    if (!identical(customerPayments, bookings)) {
      customerPayments.replaceAll(sampleAdminBookings);
    }
  }

  test(
    'Cash approval enforces half in sen and credits the amount actually paid',
    () async {
      final store = BookingStore([cash]);
      final mine = MyBookingStore(payments: store, initial: []);
      final repo = StudioRepository(bookings: store, customerBookings: mine);
      addTearDown(mine.dispose);
      addTearDown(repo.dispose);
      Future<void> pay(PaymentStage stage, double amount) =>
          repo.recordManualPayment(
            bookingRef: cash.ref,
            stage: stage,
            amount: amount,
            receivedAt: DateTime.now(),
            actor: 'Admin',
          );
      await expectLater(pay(PaymentStage.balance, 650), error);
      for (final amount in [
        0.0,
        324.99,
        324.999,
        double.nan,
        double.infinity,
      ]) {
        await expectLater(pay(PaymentStage.deposit, amount), error);
      }
      expect(store.bookings.single.balanceLocked, isTrue);
      await pay(PaymentStage.deposit, 400);
      expect(store.bookings.single.balance.amount, 250);
      await expectLater(pay(PaymentStage.balance, 249.99), error);
      await pay(PaymentStage.balance, 250);
      expect(store.bookings.single.isConfirmed, isTrue);
    },
  );

  testWidgets('Cash sheet disables approval below the required amount', (
    tester,
  ) async {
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
    await tester.tap(find.byType(Checkbox));
    for (final amount in ['1', '324.99', '-325', '325.001', '325.00']) {
      await tester.enterText(find.byType(TextField), amount);
      await tester.pumpAndSettle();
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Approve deposit'),
      );
      expect(button.onPressed != null, amount == '325.00', reason: amount);
    }
  });

  test(
    'Promotional bookings require full payment and have no balance step',
    () {
      final payments = BookingStore([]);
      final mine = MyBookingStore(payments: payments, initial: []);
      addTearDown(mine.dispose);
      mine.create(
        BookingDraft(
          ref: 'promo',
          package: samplePackages.first,
          when: DateTime(2030),
          offerPrice: 650,
        ),
        PaymentMethod.cash,
      );
      final promo = payments.bookings.single;
      expect(promo.requiredSen(PaymentStage.deposit), 65000);
      expect(
        () => promo.validatePayment(
          PaymentStage.deposit,
          PaymentStatus.paid,
          325,
        ),
        error,
      );
      expect(
        () => mine.submitPayment(
          'promo',
          PaymentStage.balance,
          PaymentMethod.cash,
        ),
        error,
      );
    },
  );

  test('Working hours reject invalid and overlapping slots but allow adjacent slots', () {
    final days = WorkingHoursStore.instance.days.toList();
    expect(WorkingHoursStore.validationError(days), isNull);
    String? check(String start, String end) {
      days[0] = DaySchedule(
        slots: [
          TimeSlot(start: '12:00 PM', end: '02:00 PM'),
          TimeSlot(start: start, end: end),
        ],
      );
      return WorkingHoursStore.validationError(days);
    }

    expect(check('09:00 AM', '12:00 PM'), isNull);
    expect(check('02:00 PM', '05:00 PM'), isNull);
    expect(check('12:00 AM', '01:00 AM'), isNull);
    for (final slot in [
      ('10:00 AM', '01:00 PM'),
      ('01:00 PM', '01:30 PM'),
      ('11:00 AM', '03:00 PM'),
      ('08:00 AM', '08:00 AM'),
      ('05:00 PM', '03:00 PM'),
      ('13:60 PM', '05:00 PM'),
    ]) {
      expect(check(slot.$1, slot.$2), isNotNull);
    }
    expect(
      () => WorkingHoursStore.instance.update(days, {}),
      throwsArgumentError,
    );
  });

  test('Only fully paid sessions that have started can be completed once', () {
    final store = BookingStore([cash, paid]);
    expect(() => store.completeBooking(cash.ref, DateTime(2030)), error);
    expect(() => store.completeBooking(paid.ref, DateTime(2025)), error);
    store.completeBooking(paid.ref, DateTime(2030));
    expect(store.byRef(paid.ref)!.isCompleted, isTrue);
    expect(() => store.completeBooking(paid.ref, DateTime(2030)), error);
    expect(store.byRef(paid.ref)!.isConfirmed, isTrue);
  });

  testWidgets('Locked admin balance URL opens the deposit instead', (
    tester,
  ) async {
    seedStudioBookings();
    final auth = AuthState(bindFirebase: false)..signInAs(AuthRole.admin);
    final router = createAppRouter(
      auth,
      initialLocation: '/admin/bookings/${cash.ref}?stage=balance',
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AdminBookingDetailScreen>(
            find.byType(AdminBookingDetailScreen),
          )
          .stage,
      PaymentStage.deposit,
    );
    for (final action in ['Call', 'Message']) {
      await tester.ensureVisible(find.byTooltip(action));
      await tester.tap(find.byTooltip(action));
      await tester.pumpAndSettle();
      expect(find.text('Customer phone number'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Customer balance links require a verified deposit', (
    tester,
  ) async {
    seedStudioBookings();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final umang = sampleAdminBookings.firstWhere(
      (b) => b.ref == 'BBS-261219-012',
    );
    final raw = DateTime.now().add(const Duration(days: 30));
    final shoot = DateTime(raw.year, raw.month, raw.day);
    final due = StudioRules.balanceDueDate(shoot);
    final updatedUmang = AdminBooking(
      ref: umang.ref,
      customerName: umang.customerName,
      packageName: umang.packageName,
      total: umang.total,
      dateLabel: '${shoot.day} ${months[shoot.month - 1]} ${shoot.year}',
      sortKey: umang.sortKey,
      dueKey: due.year * 10000 + due.month * 100 + due.day,
      balanceDue: '${due.day} ${months[due.month - 1]}',
      deposit: umang.deposit,
      balance: umang.balance,
    );
    studioRepository.bookings.replaceBooking(updatedUmang);
    if (!identical(
      studioRepository.customerBookings.payments,
      studioRepository.bookings,
    )) {
      studioRepository.customerBookings.payments.replaceBooking(updatedUmang);
    }
    studioRepository.customerSession.updateFromAuth(
      email: cash.deposit.email, name: 'Customer', phone: '', isSignUp: false,
    );
    final auth = AuthState(bindFirebase: false)..signInAs(AuthRole.customer);
    addTearDown(auth.signOut);
    final router = createAppRouter(
      auth,
      initialLocation: '/customer/bookings/${cash.ref}/balance',
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/customer/bookings/${cash.ref}',
    );
    expect(find.byType(CustomerPaymentScreen), findsNothing);
    router.go('/customer/bookings/BBS-261219-012/balance');
    await tester.pumpAndSettle();
    expect(find.byType(CustomerPaymentScreen), findsOneWidget);
  });

  testWidgets('Bookings default to session date, not creation order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminBookingsScreen(store: BookingStore(sampleAdminBookings)),
      ),
    );
    expect(
      tester.getTopLeft(find.text('Ros')).dy,
      lessThan(tester.getTopLeft(find.text('Siti')).dy),
    );
  });

  test('Schedule opens on the current date and accepts an explicit date', () {
    final before = DateTime.now();
    final date = AdminScheduleScreen().initialDate;
    expect(date.isBefore(before), isFalse);
    expect(date.isAfter(DateTime.now()), isFalse);
    expect(
      AdminScheduleScreen(initialDate: DateTime(2027)).initialDate,
      DateTime(2027),
    );
  });

  testWidgets(
    'Invalid working hours disable Save without changing the stored day',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final before = WorkingHoursStore.instance.days.first.slots.length;
      await tester.pumpWidget(
        const MaterialApp(home: AdminWorkingHoursScreen()),
      );
      await tester.tap(find.text('Edit working hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add time slot'));
      await tester.pumpAndSettle();
      expect(find.textContaining('overlapping time slots'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull,
      );
      expect(WorkingHoursStore.instance.days.first.slots.length, before);
    },
  );

  testWidgets(
    'Selecting an image previews it, saves it locally and allows removal',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = PackageStore();
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAC0lEQVR4nGNgQAYAAA4AAamRc7EAAAAASUVORK5CYII=',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AdminPackageEditScreen(
            package: store.packages.first,
            store: store,
            pickPhoto: () async => bytes,
          ),
        ),
      );
      final add = tester.widget<InkWell>(
        find.descendant(
          of: find.byTooltip('Add photo'),
          matching: find.byType(InkWell),
        ),
      );
      await tester.runAsync(add.onTap! as Future<void> Function());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove photo'), findsOneWidget);
      await tester.tap(find.text('Save package'));
      await tester.pumpAndSettle();
      expect(store.packages.first.photos, hasLength(1));
      await tester.tap(find.byTooltip('Remove photo'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove photo'), findsNothing);
    },
  );

  testWidgets('Mark as Completed is terminal and keeps both payments paid', (
    tester,
  ) async {
    final store = BookingStore([]);
    final mine = MyBookingStore(payments: store, initial: []);
    addTearDown(mine.dispose);
    mine.create(
      BookingDraft(
        ref: 'past',
        package: samplePackages.first,
        when: DateTime(2020),
      ),
      PaymentMethod.cash,
    );
    for (final stage in PaymentStage.values) {
      final p = store.byRef('past')!.paymentFor(stage);
      store.updatePayment(
        p.copyWith(status: PaymentStatus.paid, receivedAmount: p.amount),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: AdminBookingDetailScreen(bookingRef: 'past', store: store),
      ),
    );
    await tester.tap(find.text('Mark as Completed'));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Cancel confirmed booking'), findsNothing);
    expect(store.byRef('past')!.isConfirmed, isTrue);
  });

  test(
    'Package photos and completed status survive repository reload',
    () async {
      SharedPreferences.setMockInitialValues({});
      StudioRepository makeRepo() {
        final store = BookingStore([paid]);
        final mine = MyBookingStore(payments: store, initial: []);
        addTearDown(mine.dispose);
        final repo = StudioRepository(
          bookings: store,
          customerBookings: mine,
          packages: PackageStore(),
        );
        addTearDown(repo.dispose);
        return repo;
      }

      final original = makeRepo();
      await original.load();
      original.bookings.completeBooking(paid.ref, DateTime(2030));
      final photo = base64Decode('YWJj');
      original.packages.update(
        original.packages.packages.first.copyWith(photos: [photo]),
      );
      await original.flush();
      final restored = makeRepo();
      await restored.load();
      expect(restored.bookings.byRef(paid.ref)!.isCompleted, isTrue);
      expect(
        restored.packages.packages.first.photos.single,
        orderedEquals(photo),
      );
    },
  );
}
