import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:pbs_pawsitivecode/main.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_social_media_screen.dart';
import 'package:pbs_pawsitivecode/core/auth/auth_state.dart';
import 'package:pbs_pawsitivecode/core/auth/customer_session.dart';
import 'package:pbs_pawsitivecode/core/router/app_router.dart';
import 'package:pbs_pawsitivecode/core/theme/app_theme.dart';
import 'package:pbs_pawsitivecode/features/auth/admin_auth_screen.dart';
import 'package:pbs_pawsitivecode/features/auth/customer_auth_screen.dart';
import 'package:pbs_pawsitivecode/features/auth/role_selection_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_bookings_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_customers_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_dashboard_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_reviews_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_settings_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_explore_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_home_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_profile_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_app_shell.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';
import 'package:pbs_pawsitivecode/theme/design_tokens.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_packages_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';

AuthState signedInAdmin() => AuthState()..signInAs(AuthRole.admin);
AuthState signedInCustomer() => AuthState()..signInAs(AuthRole.customer);

Future<void> pumpAppRouter(
  WidgetTester tester, {
  String initialLocation = '/',
  DateTime? scheduleInitialDate,
  AuthState? auth,
}) async {
  final authState = auth ?? AuthState();
  final router = createAppRouter(
    authState,
    initialLocation: initialLocation,
    scheduleInitialDate: scheduleInitialDate,
    enableNetworkMapTiles: false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
  );
}

void expectCurrentCalendarMonth(WidgetTester tester) {
  final context = tester.element(find.byTooltip('Next month'));
  final month = MaterialLocalizations.of(context)
      .formatMonthYear(DateTime.now());
  expect(find.text(month), findsOneWidget);
}

void main() {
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

  testWidgets('app starts at role selection', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const BlackboxStudioApp());

    expect(find.text('Welcome!'), findsOneWidget);
    expect(find.text('How would you like to continue?'), findsOneWidget);
    expect(find.text('Admin password required'), findsOneWidget);
  });

  testWidgets('admin role routes through auth to the dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester);
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Studio Admin'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'admin@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.ensureVisible(find.text('Login'));
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();

    expect(find.byType(AdminDashboardScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('admin pages redirect to admin login when signed out', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester, initialLocation: '/admin/dashboard');
    await tester.pumpAndSettle();

    expect(find.byType(AdminDashboardScreen), findsNothing);
    expect(find.byType(AdminAuthScreen), findsOneWidget);
  });

  testWidgets('customer role goes straight to home without login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester);
    await tester.tap(find.text('Customer'));
    await tester.pumpAndSettle();

    expect(find.byType(CustomerHomeScreen), findsOneWidget);
    expect(find.text('Welcome back!'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('booking asks guests to sign in first', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester, initialLocation: '/customer/booking');
    await tester.pumpAndSettle();

    expect(find.byType(CustomerBookingScreen), findsNothing);
    expect(find.byType(CustomerAuthScreen), findsOneWidget);
  });

  testWidgets('admin auth shows sign-in only without self-registration', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AdminAuthScreen()));

    expect(find.text('Studio Admin'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Don’t have an account?'), findsNothing);
    expect(find.text('Sign Up'), findsNothing);
  });

  testWidgets('customer sign up includes name, phone, and requires terms', (
    tester,
  ) async {
    addTearDown(() {
      CustomerSession.instance.isAuthenticated = false;
      CustomerSession.instance.restoreProfile(null);
    });
    var submitted = false;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: CustomerAuthScreen(onSubmit: () => submitted = true),
      ),
    );

    await tester.ensureVisible(find.text('Don’t have an account? Sign Up'));
    await tester.tap(find.text('Don’t have an account? Sign Up'));
    await tester.pumpAndSettle();

    expect(find.text('Get Started Now'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(4));
    expect(find.text('terms'), findsOneWidget);
    expect(find.text('privacy policy'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'Taylor Reed');
    await tester.enterText(find.byType(TextFormField).at(1), '0123456789');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'taylor@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(3), 'securepass123');
    await tester.ensureVisible(find.text('Signup'));
    await tester.tap(find.text('Signup'));
    await tester.pumpAndSettle();

    expect(submitted, isFalse);
    expect(find.text('Please agree to the terms and policy.'), findsOneWidget);

    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.ensureVisible(find.text('Signup'));
    await tester.tap(find.text('Signup'));
    await tester.pumpAndSettle();

    expect(submitted, isTrue);
  });

  testWidgets(
    'auth fields expand across full available width on wide layouts',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: AdminAuthScreen()));

      final fieldWidth = tester.getSize(find.byType(TextFormField).first).width;
      expect(fieldWidth, 1280 - 48);
    },
  );

  testWidgets('admin dashboard shows metrics, alerts, and schedule actions', (
    tester,
  ) async {
    var paymentReviewTapped = false;
    var scheduleTapped = false;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminDashboardScreen(
          username: 'Dana',
          bookings: const [],
          now: DateTime(2026, 12, 22, 9),
          onPaymentReviewTap: () => paymentReviewTapped = true,
          onScheduleTap: () => scheduleTapped = true,
        ),
      ),
    );

    expect(find.text('Good morning, Dana!'), findsOneWidget);
    expect(find.text('RM 0'), findsOneWidget);
    expect(find.text('Total bookings'), findsOneWidget);
    expect(find.text('Pending request'), findsOneWidget);
    expect(find.text('Confirmed'), findsWidgets);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Pending verification'), findsOneWidget);
    expect(find.text('No payments need review'), findsOneWidget);

    await tester.ensureVisible(find.text('Pending verification'));
    await tester.tap(find.text('Pending verification'));
    expect(paymentReviewTapped, isTrue);

    await tester.scrollUntilVisible(find.text('No sessions today'), 300);
    expect(find.text('No sessions today'), findsOneWidget);

<<<<<<< Updated upstream
    await tester.drag(find.byType(ListView), const Offset(0, -200));
=======
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('See full schedule'));
>>>>>>> Stashed changes
    await tester.pumpAndSettle();
    await tester.tap(find.text('See full schedule'));
    expect(scheduleTapped, isTrue);
  });

  testWidgets(
    'dashboard Pending verification opens bookings filtered to pending verification',
    (tester) async {
      seedStudioBookings();
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpAppRouter(
        tester,
        initialLocation: '/admin/dashboard',
        auth: signedInAdmin(),
      );

      await tester.tap(find.text('Pending verification'));
      await tester.pumpAndSettle();

      expect(find.byType(AdminBookingsScreen), findsOneWidget);
      expect(find.text('Showing 1 of 5 bookings'), findsOneWidget);
      expect(find.text('Fong'), findsOneWidget);
      expect(find.text('Nisa'), findsNothing);
    },
  );

  testWidgets('admin dashboard metrics expand on wide screens', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AdminDashboardScreen()));

    final revenueCard = find.byKey(
      const ValueKey('dashboard-metric-Monthly revenue'),
    );
    final bookingCard = find.byKey(
      const ValueKey('dashboard-metric-Total bookings'),
    );
    expect(tester.getSize(revenueCard).width, greaterThan(400));
    expect(tester.getSize(bookingCard).width, greaterThan(200));
  });

  testWidgets('admin bookings show deposit, balance, filters, and details', (
    tester,
  ) async {
    AdminBooking? selected;
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminBookingsScreen(
          store: BookingStore(sampleAdminBookings),
          onBookingSelected: (b) => selected = b,
        ),
      ),
    );

    expect(find.text('Showing 5 of 5 bookings'), findsOneWidget);
    expect(find.text('Fong'), findsOneWidget);
    expect(find.text('Siti'), findsOneWidget);
    expect(find.text('Wedding Classic · RM 1,400'), findsNWidgets(3));
    expect(find.text('Locked'), findsNWidgets(3));
    expect(find.text('See details'), findsNWidgets(5));

    await tester.tap(find.text('Rejected').first); // filter chip
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 5 bookings'), findsOneWidget);
    expect(find.text('Ros'), findsOneWidget);
    expect(find.text('Fong'), findsNothing);

    await tester.tap(find.text('All').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('See details').first);
    expect(selected?.customerName, 'Fong');
  });

  testWidgets('admin can approve a QR deposit and it turns paid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = BookingStore(sampleAdminBookings);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminBookingDetailScreen(
          bookingRef: 'BBS-261212-014',
          store: store,
        ),
      ),
    );

    await tester.tap(find.text('Approve deposit'));
    await tester.pumpAndSettle();
    expect(find.text('Review deposit'), findsOneWidget);

    final checks = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(CheckboxListTile),
    );
    for (var i = 0; i < 3; i++) {
      await tester.tap(checks.at(i));
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Approve deposit'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Deposit payment approved'), findsOneWidget);
    expect(find.text('Back to booking'), findsOneWidget);
    expect(store.byRef('BBS-261212-014')!.deposit.status, PaymentStatus.paid);
  });

  testWidgets('packages list shows prices and filters by category', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminPackagesScreen(store: PackageStore()),
      ),
    );

    expect(find.text('Wedding Classic'), findsOneWidget);
    expect(find.text('RM 1,200 · 2 hr'), findsOneWidget);
    expect(find.text('Hidden'), findsOneWidget);

    await tester.ensureVisible(find.text('Maternity').first);
    await tester.tap(find.text('Maternity').first); // filter chip
    await tester.pumpAndSettle();
    expect(find.text('Wedding Classic'), findsNothing);
    expect(find.text('Maternity Glow'), findsOneWidget);
  });

  testWidgets('Booking destination opens AdminBookingsScreen', (tester) async {
    seedStudioBookings();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/admin/dashboard',
      auth: signedInAdmin(),
    );

    await tester.tap(find.text('Booking').last);
    await tester.pumpAndSettle();
    expect(find.byType(AdminBookingsScreen), findsOneWidget);
    expect(find.text('Fong'), findsOneWidget);
  });

  testWidgets('customer list search and filters update grouped bookings', (
    tester,
  ) async {
    CustomerBooking? selectedBooking;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminCustomerScreen(
          bookings: sampleCustomerBookings,
          onBookingSelected: (booking) => selectedBooking = booking,
        ),
      ),
    );

    expect(find.text('Customer'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('ALL'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Unpaid'), findsWidgets);
    expect(find.text('Past'), findsOneWidget);
    expect(find.text('Dayang'), findsOneWidget);
    expect(find.text('Fong'), findsOneWidget);
    expect(find.text('Ros'), findsOneWidget);

    await tester.tap(find.text('Unpaid'));
    await tester.pumpAndSettle();
    expect(find.text('Fong'), findsOneWidget);
    expect(find.text('Dayang'), findsNothing);
    expect(find.text('Ros'), findsNothing);

    await tester.tap(find.text('ALL'));
    await tester.enterText(find.byType(TextField), 'Ros');
    await tester.pumpAndSettle();
    expect(find.text('Ros'), findsNWidgets(2));
    expect(find.text('Fong'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Dayang'), findsOneWidget);

    await tester.tap(find.text('Dayang'));
    expect(selectedBooking?.customerName, 'Dayang');
  });

  testWidgets('Customer destination opens AdminCustomerScreen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/admin/dashboard',
      auth: signedInAdmin(),
    );

    await tester.tap(find.text('Customer').last);
    await tester.pumpAndSettle();
    expect(find.byType(AdminCustomerScreen), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
  });

  testWidgets('admin reviews filter and update public profile visibility', (
    tester,
  ) async {
    AdminReview? replyReview;
    AdminReview? visibilityReview;
    bool? visibilityValue;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminReviewsScreen(
          reviews: [
            AdminReview(
              id: 'review-fong',
              customerName: 'Fong',
              category: PackageCategory.maternity,
              session: 'Maternity Photo',
              date: DateTime(2026, 8, 28),
              rating: 5,
              review: 'I felt comfortable the whole time.',
              isPublic: true,
            ),
            AdminReview(
              id: 'review-siti',
              customerName: 'Siti',
              category: PackageCategory.wedding,
              session: 'Wedding Photo',
              date: DateTime(2026, 8, 30),
              rating: 3,
              review: 'The price is too expensive.',
              isPublic: false,
              adminReply: 'Thank you, Siti for your review.',
            ),
          ],
          onReplySelected: (review) => replyReview = review,
          onPublicProfileChanged: (review, isPublic) {
            visibilityReview = review;
            visibilityValue = isPublic;
          },
        ),
      ),
    );

    expect(find.text('4.0'), findsOneWidget);
    expect(find.text('2 reviews'), findsOneWidget);
    expect(find.text('Wedding'), findsWidgets);
    expect(find.text('Maternity'), findsWidgets);
    expect(find.text('Pre-Wed'), findsWidgets);
    expect(find.text('Graduation'), findsWidgets);
    expect(find.text('Maternity Photo - 28 August 2026'), findsOneWidget);
    expect(find.text('Fong'), findsOneWidget);
    expect(find.text('Siti'), findsOneWidget);
    expect(
      find.text('Your reply: Thank you, Siti for your review.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Wedding').last);
    await tester.pumpAndSettle();
    expect(find.text('Siti'), findsOneWidget);
    expect(find.text('Fong'), findsNothing);

    await tester.ensureVisible(find.byType(Switch));
    final toggleMouseRegion = find
        .ancestor(of: find.byType(Switch), matching: find.byType(MouseRegion))
        .first;
    expect(
      tester.widget<MouseRegion>(toggleMouseRegion).cursor,
      SystemMouseCursors.click,
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(visibilityReview?.customerName, 'Siti');
    expect(visibilityValue, isTrue);

    await tester.tap(find.text('Edit Reply'));
    expect(replyReview?.customerName, 'Siti');
  });

  testWidgets('Reviews destination opens AdminReviewsScreen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/admin/dashboard',
      auth: signedInAdmin(),
    );

    await tester.tap(find.text('Reviews').last);
    await tester.pumpAndSettle();
    expect(find.byType(AdminReviewsScreen), findsOneWidget);
    expect(find.text('0 reviews'), findsOneWidget);
    expect(find.text('No reviews yet.'), findsOneWidget);
  });

  testWidgets('admin settings show contact info and management actions', (
    tester,
  ) async {
    BusinessManagementSection? selectedSection;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: AdminSettingsScreen(
          accountName: 'ADMIN',
          phone: '+60 12-3456789',
          email: 'admin@example.com',
          onSectionSelected: (section) => selectedSection = section,
        ),
      ),
    );

    expect(find.text('Setting'), findsOneWidget);
    expect(find.text('ADMIN'), findsOneWidget);
    expect(find.text('Admin account'), findsOneWidget);
    expect(find.text('+60 12-3456789'), findsOneWidget);
    expect(find.text('admin@example.com'), findsOneWidget);
    expect(find.text('Business management'), findsOneWidget);
    expect(find.text('Packages & prices'), findsOneWidget);
    expect(find.text('Working hours'), findsOneWidget);
    expect(find.text('Offer'), findsOneWidget);
    expect(find.text('Social media'), findsOneWidget);

    await tester.tap(find.text('Packages & prices'));
    expect(selectedSection, BusinessManagementSection.packagesAndPrices);
  });

  testWidgets('Setting destination opens AdminSettingsScreen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/admin/dashboard',
      auth: signedInAdmin(),
    );

    await tester.tap(find.text('Setting').last);
    await tester.pumpAndSettle();
    expect(find.byType(AdminSettingsScreen), findsOneWidget);
    expect(find.text('Packages & prices'), findsOneWidget);
  });

  testWidgets('AdminAppShell uses AdminDashboardScreen for dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/admin/dashboard',
      auth: signedInAdmin(),
    );

    expect(find.byType(AdminDashboardScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('customer home shows booking categories and calendar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester, initialLocation: '/customer/home');

    expect(find.text('Good morning, Username!'), findsOneWidget);
    expect(find.text('Capture your moments'), findsOneWidget);
    expect(find.text('2027 Wedding Early Bird'), findsOneWidget);
    await tester.tap(find.text('2027 Wedding Early Bird'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('RM999'), findsWidgets);
    expect(tester.getSize(find.byType(PageView).last).height, greaterThan(300));
    for (final price in ['RM250', 'RM350']) {
      await tester.tap(find.byTooltip('Next offer'));
      await tester.pumpAndSettle();
      expect(find.text(price), findsWidgets);
    }
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Book for photoshoots'), findsOneWidget);
    expect(find.text('Wedding'), findsOneWidget);
    expect(find.text('Maternity'), findsOneWidget);
    expect(find.text('Convocation'), findsOneWidget);
    expectCurrentCalendarMonth(tester);
    await tester.scrollUntilVisible(
      find.text('Contact studio'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.pumpAndSettle();

    expect(find.text('Contact studio'), findsOneWidget);
  });

  testWidgets('customer explore filters style cards', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester, initialLocation: '/customer/explore');

    expect(find.byType(CustomerExploreScreen), findsOneWidget);
    expect(find.text('Find your style with us!'), findsOneWidget);
    expect(find.text('Engagement'), findsOneWidget);
    await tester.tap(find.text('Convocation').first);
    await tester.pumpAndSettle();
    expect(find.text('Convocation'), findsNWidgets(2));
    expect(find.text('Engagement'), findsNothing);
    await tester.tap(find.text('Convocation').last);
    await tester.pumpAndSettle();
    expect(find.text('Request a quote on WhatsApp'), findsNothing);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.text('Wedding Classic'), findsNothing);
  });

  testWidgets('customer booking asks for location before confirming', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/customer/booking',
      auth: signedInCustomer(),
    );

    expect(find.byType(CustomerBookingScreen), findsOneWidget);
    expect(find.text('Choose a location to continue'), findsOneWidget);
    final confirmButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Confirm'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(confirmButton.onPressed, isNull);
    await tester.scrollUntilVisible(
      find.byTooltip('Next month'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expectCurrentCalendarMonth(tester);
  });

  testWidgets('customer profile includes booking history and social links', (
    tester,
  ) async {
    // Keep the confirmed Wedding Classic shoot upcoming even after the seed dates expire.
    seedStudioBookings();
    final originalBookings = myBookingStore.bookings;
    final originalCustomerBookings = studioRepository.customerBookings.bookings;
    addTearDown(() {
      myBookingStore.replaceAll(originalBookings);
      if (!identical(studioRepository.customerBookings, myBookingStore)) {
        studioRepository.customerBookings.replaceAll(originalCustomerBookings);
      }
    });
    final seeded = [
      MyBooking(
        ref: 'BBS-261220-011',
        when: DateTime.now().add(const Duration(days: 7)),
        // ...existing fields unchanged
      ),
    ];
    myBookingStore.replaceAll(seeded);
    if (!identical(studioRepository.customerBookings, myBookingStore)) {
      studioRepository.customerBookings.replaceAll(seeded);
    }
    final customerSession = CustomerSession.instance;
    customerSession.updateFromAuth(
      email: 'dayang@example.com',
      name: 'Dayang',
      phone: '+60 12-3456789',
      isSignUp: true,
    );
    customerSession.isAuthenticated = true;
    addTearDown(() => customerSession.isAuthenticated = false);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/customer/profile',
      auth: signedInCustomer(),
    );

    expect(find.byType(CustomerProfileScreen), findsOneWidget);
    expect(find.text('Dayang'), findsOneWidget);
    expect(find.text('Upcoming shoots'), findsOneWidget);
    expect(find.text('Wedding'), findsWidgets);
    expect(find.text('Wedding Classic'), findsNothing);
    expect(find.text('Confirmed'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Booking history'), 300);
    expect(find.text('Booking history'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('No past bookings yet.'), 300);
    expect(find.text('No past bookings yet.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Settings'), 300);
    expect(find.text('Booking reminder'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    await tester.scrollUntilVisible(find.text('Facebook'), 300);
    expect(find.text('Stay connected'), findsOneWidget);
    expect(find.text('Facebook'), findsOneWidget);
    expect(find.text('Instagram'), findsOneWidget);

    final store = SocialLinkStore.instance;
    final original = store.links;
    addTearDown(() => store.replaceAll(original));
    store.replaceAll([]);
    await tester.pumpAndSettle();
    expect(find.text('Stay connected'), findsNothing);
    expect(find.text('Facebook'), findsNothing);
    expect(find.text('Instagram'), findsNothing);
  });

  testWidgets('customer shell uses a navigation rail on wide viewports', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(tester, initialLocation: '/customer/home');

    expect(find.byType(CustomerAppShell), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('admin settings back button returns to dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/admin/settings',
      auth: signedInAdmin(),
    );

    final backButton = find.byTooltip('Back');
    final backMouseRegion = find
        .ancestor(of: backButton, matching: find.byType(MouseRegion))
        .first;
    expect(
      tester.widget<MouseRegion>(backMouseRegion).cursor,
      SystemMouseCursors.click,
    );
    await tester.tap(backButton);
    await tester.pumpAndSettle();

    expect(find.byType(AdminDashboardScreen), findsOneWidget);
  });

  testWidgets('customer booking back button returns home', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      initialLocation: '/customer/booking',
      auth: signedInCustomer(),
    );

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(CustomerHomeScreen), findsOneWidget);
  });

  testWidgets('role cards describe each role and report selections', (
    tester,
  ) async {
    final selectedRoles = <UserRole>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: RoleSelectionScreen(onRoleSelected: selectedRoles.add),
      ),
    );

    expect(find.text('Welcome!'), findsOneWidget);
    expect(
      find.text('Browse styles, check dates and book your photoshoot'),
      findsOneWidget,
    );
    expect(find.text('Admin password required'), findsOneWidget);
    final clickableMouseRegions = tester
        .widgetList<MouseRegion>(find.byType(MouseRegion))
        .where((region) => region.cursor == SystemMouseCursors.click);
    expect(clickableMouseRegions, hasLength(2));

    await tester.tap(find.text('Customer'));
    await tester.pump();
    expect(selectedRoles, [UserRole.customer]);

    await tester.ensureVisible(find.text('Admin'));
    await tester.tap(find.text('Admin'));
    await tester.pump();
    expect(selectedRoles, [UserRole.customer, UserRole.admin]);
  });

  testWidgets('role cards expand responsively on wide screens', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: RoleSelectionScreen()));

    final cardFinder = find.byWidgetPredicate(
      (widget) =>
          widget is AnimatedContainer &&
          widget.duration == const Duration(milliseconds: 150),
    );
    final cards = tester.widgetList<AnimatedContainer>(cardFinder);
    expect(cards, hasLength(2));
    expect(tester.getSize(cardFinder.first).width, greaterThan(400));
  });

  testWidgets('role cards fit compact phone widths', (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: RoleSelectionScreen()));

    expect(tester.takeException(), isNull);
    expect(find.text('Admin password required'), findsOneWidget);
  });

  test('design tokens define the shared studio palette and card radius', () {
    expect(DesignTokens.background, const Color(0xFF1A1A1A));
    expect(DesignTokens.studioYellow, const Color(0xFFFFD600));
    expect(DesignTokens.alertPink, const Color(0xFFFFCDD2));
    expect(DesignTokens.confirmedGreen, const Color(0xFF2E7D32));
    expect(DesignTokens.cardRadius, 16);
  });

  test('app theme assigns Fraunces headings and PT Sans body styles', () {
    final textTheme = AppTheme.dark.textTheme;

    expect(
      textTheme.displayLarge?.fontFamily,
      GoogleFonts.fraunces().fontFamily,
    );
    expect(
      textTheme.headlineMedium?.fontFamily,
      GoogleFonts.fraunces().fontFamily,
    );
    expect(textTheme.titleLarge?.fontFamily, GoogleFonts.ptSans().fontFamily);
    expect(textTheme.bodyLarge?.fontFamily, GoogleFonts.ptSans().fontFamily);
    expect(textTheme.bodyMedium?.fontFamily, GoogleFonts.ptSans().fontFamily);
    expect(textTheme.labelLarge?.fontFamily, GoogleFonts.ptSans().fontFamily);
    expect(AppTheme.dark.scaffoldBackgroundColor, const Color(0xFF1A1A1A));
    expect(AppTheme.dark.colorScheme.primary, const Color(0xFFFFD600));
  });

  testWidgets('See full schedule opens the admin schedule', (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpAppRouter(
      tester,
      scheduleInitialDate: DateTime(2026, 12, 12),
      initialLocation: '/admin/dashboard',
      auth: signedInAdmin(),
    );

    await tester.ensureVisible(find.text('See full schedule'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('See full schedule'));
    await tester.pumpAndSettle();

    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('2 bookings'), findsOneWidget);
  });

  testWidgets(
    'tapping a schedule entry shows matching status, opens booking detail, and back returns to schedule',
    (tester) async {
      seedStudioBookings();
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpAppRouter(
        tester,
        initialLocation: '/admin/schedule',
        scheduleInitialDate: DateTime(2026, 12, 12),
        auth: signedInAdmin(),
      );

      await tester.tap(find.text('13'));
      await tester.pumpAndSettle();

      // Ros's status on the schedule matches BookingStore (Rejected).
      expect(find.text('Rejected'), findsOneWidget);

      await tester.ensureVisible(find.text('Graduation'));
      await tester.tap(find.text('Graduation'));
      await tester.pumpAndSettle();

      expect(find.byType(AdminBookingDetailScreen), findsOneWidget);
      expect(find.text('BBS-261213-013'), findsOneWidget);
      expect(find.text('Ros'), findsOneWidget);
      expect(find.text('Rejected'), findsWidgets);

      // Pressing the back (<) button returns to the schedule page.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Schedule'), findsOneWidget);
      expect(find.text('Graduation'), findsOneWidget);
    },
  );
}
