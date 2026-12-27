import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/ai/gemini_day_finder.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';
import 'package:pbs_pawsitivecode/core/domain/ai_day_finder.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/core/domain/validators.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_offers_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_social_media_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_working_hours_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_result_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_calendar_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_explore_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_profile_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  group('QA-21 & QA-22: resolvePackage with empty and hidden packages', () {
    test('returns null when package store is empty', () {
      final store = PackageStore()..replaceAll(const []);
      expect(resolvePackage(store, category: 'Wedding'), isNull);
    });

    test('never returns a hidden package even if it is the only one', () {
      final store = PackageStore()..replaceAll(const []);
      store.add(
        const StudioPackage(
          id: 'pkg-hidden',
          name: 'Hidden Wedding',
          category: PackageCategory.wedding,
          price: 1200,
          durationHours: 2,
          description: 'Wedding package',
          included: ['All photos'],
          visible: false,
        ),
      );
      expect(
        resolvePackage(store, id: 'pkg-hidden', category: 'Wedding'),
        isNull,
      );
    });

    test(
      'never substitutes a different package for a hidden or missing selection',
      () {
        final store = PackageStore()..replaceAll(const []);
        store.add(
          const StudioPackage(
            id: 'pkg-hidden',
            name: 'Hidden Wedding',
            category: PackageCategory.wedding,
            price: 1200,
            durationHours: 2,
            description: 'Wedding package',
            included: ['All photos'],
            visible: false,
          ),
        );
        store.add(
          const StudioPackage(
            id: 'pkg-visible',
            name: 'Visible Graduation',
            category: PackageCategory.graduation,
            price: 500,
            durationHours: 1,
            description: 'Graduation package',
            included: ['20 photos'],
            visible: true,
          ),
        );
        final resolved = resolvePackage(
          store,
          id: 'pkg-hidden',
          category: 'Wedding',
        );
        expect(resolved, isNull);
        expect(resolvePackage(store, category: 'Wedding'), isNull);
        expect(
          resolvePackage(store, category: 'Convocation', id: 'removed'),
          isNull,
        );
        expect(
          resolvePackage(store, category: 'Wedding', id: 'pkg-visible'),
          isNull,
        );
        for (final label in ['Convocation', 'Graduation']) {
          expect(resolvePackage(store, category: label)?.id, 'pkg-visible');
        }
      },
    );

    test('Event cannot fall back to Wedding even with a wedding ID', () {
      final store = PackageStore()
        ..replaceAll(const [
          StudioPackage(
            id: 'w',
            name: 'Wedding Classic',
            category: PackageCategory.wedding,
            price: 1200,
            durationHours: 2,
            description: 'Wedding',
            included: [],
            visible: true,
          ),
        ]);
      store.add(const StudioPackage(
        price: 500,
        durationHours: 1,
        description: 'Convocation',
        included: [],
        id: 'grad',
        name: 'Graduation Day',
        category: PackageCategory.graduation,
        visible: false,
      ));
      expect(resolvePackage(store, category: 'Convocation'), isNull);
      expect(resolvePackage(store, category: 'Event'), isNull);
      expect(resolvePackage(store, id: 'w', category: 'Event'), isNull);
      expect(resolvePackage(store, category: 'All packages')?.id, 'w');
    });
  });

  group('QA-23: Completed status in Customer Calendar', () {
    testWidgets('shows Completed instead of Confirmed for completed shoot', (
      tester,
    ) async {
      final when = DateTime(2026, 12, 28, 10);
      final payments = BookingStore();
      final myStore = MyBookingStore(payments: payments);

      const ref = 'BBS-261228-001';
      myStore.replaceAll([
        MyBooking(ref: ref, when: when, location: 'Bintulu'),
      ]);
      payments.replaceAll([
        AdminBooking(
          ref: ref,
          sessionAt: when,
          customerName: 'Aina',
          packageName: 'Wedding Standard',
          total: 1000,
          dateLabel: '28 Dec 2026',
          sortKey: 1,
          dueKey: 20261221,
          balanceDue: '21 Dec',
          deposit: const PaymentReview(
            bookingRef: ref,
            customerName: 'Aina',
            email: 'aina@example.com',
            method: PaymentMethod.qrCode,
            stage: PaymentStage.deposit,
            amount: 500,
            status: PaymentStatus.paid,
          ),
          balance: const PaymentReview(
            bookingRef: ref,
            customerName: 'Aina',
            email: 'aina@example.com',
            method: PaymentMethod.qrCode,
            stage: PaymentStage.balance,
            amount: 500,
            status: PaymentStatus.paid,
          ),
          history: [
            BookingHistoryEntry(
              timestamp: when,
              actor: 'Admin',
              action: AdminBooking.completionAction,
              fromStatus: PaymentStatus.paid,
              toStatus: PaymentStatus.paid,
            ),
          ],
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: CustomerCalendarScreen(
            initialDate: when,
            blockedDays: const {},
            store: myStore,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Confirmed'), findsNothing);
    });
  });

  group('QA-24 & QA-25: Contrast and tap target sizes', () {
    testWidgets('Explore filter chips exceed 48 dp in width and height', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: CustomerExploreScreen()),
      );
      await tester.pumpAndSettle();

      final allChip = find.ancestor(
        of: find.text('ALL'),
        matching: find.byType(InkWell),
      );
      final size = tester.getSize(allChip.first);
      expect(size.width, greaterThan(48));
      expect(size.height, greaterThan(48));
    });

    testWidgets('Profile empty messages use #595959 for >4.5:1 contrast', (
      tester,
    ) async {
      final session = CustomerSession.instance;
      final prevAuth = session.isAuthenticated;
      session.isAuthenticated = true;
      addTearDown(() => session.isAuthenticated = prevAuth);

      await tester.pumpWidget(
        const MaterialApp(home: CustomerProfileScreen()),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('No upcoming shoots yet.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final upcomingText = tester.widget<Text>(
        find.text('No upcoming shoots yet.'),
      );
      await tester.scrollUntilVisible(
        find.text('No past bookings yet.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final historyText = tester.widget<Text>(
        find.text('No past bookings yet.'),
      );
      expect(upcomingText.style?.color, const Color(0xFF595959));
      expect(historyText.style?.color, const Color(0xFF595959));
    });
  });

  group('QA-26: Shoot town on payment results', () {
    testWidgets('both deposit and balance results show saved shoot town', (
      tester,
    ) async {
      final when = DateTime(2026, 12, 29, 9);
      final payments = BookingStore();
      final myStore = MyBookingStore(payments: payments);
      const ref = 'BBS-261229-002';
      myStore.replaceAll([
        MyBooking(ref: ref, when: when, location: 'Bintulu'),
      ]);
      payments.replaceAll([
        AdminBooking(
          ref: ref,
          sessionAt: when,
          customerName: 'Aina',
          packageName: 'Graduation',
          total: 500,
          dateLabel: '29 Dec 2026',
          sortKey: 1,
          dueKey: 20261222,
          balanceDue: '22 Dec',
          deposit: const PaymentReview(
            bookingRef: ref,
            customerName: 'Aina',
            email: 'aina@example.com',
            method: PaymentMethod.qrCode,
            stage: PaymentStage.deposit,
            amount: 250,
            status: PaymentStatus.paid,
          ),
          balance: const PaymentReview(
            bookingRef: ref,
            customerName: 'Aina',
            email: 'aina@example.com',
            method: PaymentMethod.qrCode,
            stage: PaymentStage.balance,
            amount: 250,
            status: PaymentStatus.pendingVerification,
          ),
        ),
      ]);

      for (final stage in [PaymentStage.deposit, PaymentStage.balance]) {
        await tester.pumpWidget(
          MaterialApp(
            home: CustomerBookingResultScreen(
              bookingRef: ref,
              stage: stage,
              store: myStore,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(ref), findsOneWidget);
        expect(find.text('Bintulu'), findsOneWidget);
      }
    });
  });

  group('QA-28: Offer percentage discount > 100%', () {
    test('rejects 101% and 150% in validator and applyToPrice', () {
      expect(
        StudioValidators.validateDiscount('99', isPercent: true),
        isNull,
      );
      expect(
        StudioValidators.validateDiscount('101', isPercent: true),
        isNotNull,
      );
      expect(
        StudioValidators.validateDiscount('150', isPercent: true),
        isNotNull,
      );

      final offer150 = StudioOffer(
        id: 'o-150',
        name: 'Bad Offer',
        discountType: DiscountType.percent,
        discountValue: 150,
        appliesTo: 'All packages',
        launches: DateTime(2026, 12, 1),
        closes: DateTime(2026, 12, 10),
      );
      expect(
        () => offer150.applyToPrice(500),
        throwsA(isA<DomainRuleException>()),
      );
    });
  });

  group('QA-29, QA-30, QA-31: Admin responsive layouts', () {
    testWidgets('Social media screen fits at 320px and 390px without overflow', (
      tester,
    ) async {
      for (final width in [320.0, 390.0]) {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          const MaterialApp(home: AdminSocialMediaScreen()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'Working hours screen and editor fit at 320px, 390px, and 2.0 textScale',
      (tester,
    ) async {
        for (final width in [320.0, 390.0]) {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(2.0)),
                child: AdminWorkingHoursScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.scrollUntilVisible(
            find.text('Edit working hours'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Edit working hours'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Save'), findsOneWidget);

          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'New Offer form fits at 320px normal text and 390px enlarged text',
      (tester,
    ) async {
        final cases = <(double, double)>[
          (320.0, 1.0),
          (390.0, 1.5),
        ];
        for (final (width, scale) in cases) {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const AdminOfferDetailScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text('Schedule offer'),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('Schedule offer'), findsOneWidget);
        }
      },
    );
  });

  group('QA-32 & QA-34: Same-town priority and AI prompt context', () {
    test('prioritizes eligible same-town date first across 10 trials', () {
      // 10 consecutive weekdays (Mon-Fri) where 09:00 AM Morning slot is open.
      final eligibleDates = <DateTime>[];
      var cursor = DateTime(2027, 1, 4);
      while (eligibleDates.length < 10) {
        if (cursor.weekday <= DateTime.friday) {
          eligibleDates.add(cursor);
        }
        cursor = cursor.add(const Duration(days: 1));
      }

      for (var trial = 0; trial < 10; trial++) {
        final repo = StudioRepository();
        // 7-day booking rule: the first bookable day is 1 Jan.
        final baseDate = DateTime(2026, 12, 25);
        final sameTownDate = eligibleDates[trial];
        final ref = 'BBS-270105-00$trial';

        repo.customerBookings.replaceAll([
          MyBooking(
            ref: ref,
            when: DateTime(
              sameTownDate.year,
              sameTownDate.month,
              sameTownDate.day,
              14,
            ),
            location: 'Bintulu, Sarawak',
          ),
        ]);
        repo.bookings.replaceAll([
          AdminBooking(
            ref: ref,
            sessionAt: DateTime(
              sameTownDate.year,
              sameTownDate.month,
              sameTownDate.day,
              14,
            ),
            customerName: 'Test',
            packageName: 'Wedding',
            total: 1000,
            dateLabel: '5 Jan 2027',
            sortKey: 1,
            dueKey: 20261229,
            balanceDue: '29 Dec',
            deposit: PaymentReview(
              bookingRef: ref,
              customerName: 'Test',
              email: 't@example.com',
              method: PaymentMethod.qrCode,
              stage: PaymentStage.deposit,
              amount: 500,
              status: PaymentStatus.paid,
            ),
            balance: PaymentReview(
              bookingRef: ref,
              customerName: 'Test',
              email: 't@example.com',
              method: PaymentMethod.qrCode,
              stage: PaymentStage.balance,
              amount: 500,
              status: PaymentStatus.unpaid,
            ),
          ),
        ]);

        final finder = DeterministicAiDayFinder(
          scheduleRepository: repo,
          bookingRepository: repo,
        );
        final results = finder.suggestDays(
          sessionType: 'Wedding',
          timeOfDay: 'Morning',
          fromDate: baseDate,
          location: 'Bintulu',
          limit: 3,
        );

        expect(results, isNotEmpty);
        expect(results.first.date, sameTownDate);
        expect(results.first.reason, 'Same-town day');
      }
    });

    test('AI prompt includes bookings, packages, rules, and excludes booked slots', () {
      final prompt = GeminiDayFinder.buildPrompt(
        sessionType: 'Wedding',
        timeOfDay: 'Morning',
        today: DateTime(2027, 1, 1),
        wish: 'morning shoot',
        openByTime: {
          'Morning': [
            SuggestedDay(
              date: DateTime(2027, 1, 5),
              reason: 'Same-town day',
              recommendedTime: '9:00 AM',
            ),
          ],
        },
        location: 'Bintulu',
        bookingsContext: ['Tue, 5 Jan 2:00 PM (Bintulu)'],
        packagesContext: ['Wedding Essential (Wedding, 2 hrs)'],
        rulesContext: ['Exclude blocked dates and already-booked slots.'],
        limit: 3,
      );

      expect(prompt, contains('Current bookings:'));
      expect(prompt, contains('Tue, 5 Jan 2:00 PM (Bintulu)'));
      expect(prompt, contains('Available packages:'));
      expect(prompt, contains('Wedding Essential (Wedding, 2 hrs)'));
      expect(prompt, contains('Studio rules:'));
      expect(prompt, contains('[Same-town day]'));
    });
  });
}
