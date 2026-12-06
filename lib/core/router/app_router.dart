import 'package:go_router/go_router.dart';

import '../../features/auth/admin_auth_screen.dart';
import '../../features/auth/customer_auth_screen.dart';
import '../../features/auth/role_selection_screen.dart';
import '../../features/admin/admin_booking_detail_screen.dart';
import '../../features/admin/admin_bookings_screen.dart';
import '../../features/admin/admin_client_detail_screen.dart';
import '../../features/admin/admin_customers_screen.dart';
import '../../features/admin/admin_dashboard_screen.dart';
import '../../features/admin/admin_offers_screen.dart';
import '../../features/admin/admin_package_edit.dart';
import '../../features/admin/admin_packages_screen.dart';
import '../../features/admin/admin_reviews_screen.dart';
import '../../features/admin/admin_schedule_screen.dart';
import '../../features/admin/admin_settings_screen.dart';
import '../../features/admin/admin_shell.dart';
import '../../features/admin/admin_social_media_screen.dart';
import '../../features/admin/admin_working_hours_screen.dart';
import '../../features/admin/models/payment_review.dart';
import '../../features/admin/models/studio_package.dart';
import '../../features/customer/customer_app_shell.dart';
import '../../features/customer/customer_booking_screen.dart';
import '../../features/customer/customer_explore_screen.dart';
import '../../features/customer/customer_home_screen.dart';
import '../../features/customer/customer_profile_screen.dart';
import '../../features/customer/customer_booking_detail_screen.dart';
import '../../features/customer/customer_booking_result_screen.dart';
import '../../features/customer/customer_calendar_screen.dart';
import '../../features/customer/customer_legal_screen.dart';
import '../../features/customer/customer_package_detail_screen.dart';
import '../../features/customer/customer_payment_fix_screen.dart';
import '../../features/customer/customer_payment_screen.dart';
import '../../features/customer/customer_saved_screen.dart';
import '../../features/customer/customer_summary_screen.dart';
import '../../features/customer/models/my_booking.dart';
import '../auth/auth_state.dart';
import '../state/studio_repository.dart';

final authState = AuthState();
final appRouter = createAppRouter(authState);

GoRouter createAppRouter(
  AuthState auth, {
  String initialLocation = '/',
  bool enableNetworkMapTiles = true,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;

      // Admin pages: must be signed in as admin
      final isAdminArea = loc.startsWith('/admin') && loc != '/admin/login';
      if (isAdminArea && !auth.isAdmin) return '/admin/login';

      // Booking: must be signed in (browsing stays open)
      // Booking and checkout: must be signed in (browsing stays open)
      final needsLogin =
          loc.startsWith('/customer/booking') ||
          loc.startsWith('/customer/bookings') ||
          loc.startsWith('/customer/saved') ||
          loc.startsWith('/customer/checkout');
      if (needsLogin && !auth.isSignedIn) {
        final from = Uri.encodeComponent(state.uri.toString());
        return '/customer/login?from=$from';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => RoleSelectionScreen(
          onRoleSelected: (role) {
            context.go(
              role == UserRole.admin ? '/admin/login' : '/customer/home',
            );
          },
        ),
      ),
      GoRoute(
        path: '/admin/login',
        builder: (context, state) => AdminAuthScreen(
          onSubmit: (_) {
            auth.signInAs(AuthRole.admin);
            context.go('/admin/dashboard');
          },
        ),
      ),
      GoRoute(
        path: '/customer/login',
        builder: (context, state) => CustomerAuthScreen(
          onBack: () => context.go('/customer/home'),
          onSubmit: () {
            auth.signInAs(AuthRole.customer);
            context.go(state.uri.queryParameters['from'] ?? '/customer/home');
          },
        ),
      ),

      // ---- Admin pages without the bottom navigation -----------------------
      GoRoute(
        path: '/admin/bookings/:ref',
        builder: (context, state) {
          final stage = state.uri.queryParameters['stage'] == 'balance'
              ? PaymentStage.balance
              : PaymentStage.deposit;
          final backLocation =
              state.uri.queryParameters['from'] ?? '/admin/bookings';
          return AdminBookingDetailScreen(
            bookingRef: state.pathParameters['ref']!,
            stage: stage,
            backLocation: backLocation,
          );
        },
      ),
      GoRoute(
        path: '/admin/schedule',
        builder: (context, state) => AdminScheduleScreen(
          onEntrySelected: (entry) {
            final booking = bookingStore.findForSchedule(
              bookingRef: entry.bookingRef,
              client: entry.client,
              sessionType: entry.sessionType,
            );
            if (booking == null) {
              context.go('/admin/bookings');
              return;
            }
            context.push(
              '/admin/bookings/${booking.ref}'
              '?stage=${booking.current.stage.name}'
              '&from=${Uri.encodeQueryComponent('/admin/schedule')}',
            );
          },
        ),
      ),
      GoRoute(
        path: '/admin/packages',
        builder: (context, state) => AdminPackagesScreen(
          onAdd: () => context.go('/admin/packages/new'),
          onEdit: (p) => context.go('/admin/packages/${p.id}'),
        ),
      ),
      // "new" must come before ":id"
      GoRoute(
        path: '/admin/packages/new',
        builder: (context, state) =>
            AdminPackageEditScreen(onDone: () => context.go('/admin/packages')),
      ),
      GoRoute(
        path: '/admin/packages/:id',
        redirect: (context, state) =>
            packageStore.byId(state.pathParameters['id']!) == null
            ? '/admin/packages'
            : null,
        builder: (context, state) => AdminPackageEditScreen(
          package: packageStore.byId(state.pathParameters['id']!),
          onDone: () => context.go('/admin/packages'),
        ),
      ),
      GoRoute(
        path: '/admin/customers/:name',
        builder: (context, state) => AdminClientDetailScreen(
          name: state.pathParameters['name']!,
          onReply: () => context.go('/admin/reviews'),
        ),
      ),

      // ---- Admin shell (bottom navigation) ---------------------------------
      ShellRoute(
        builder: (context, state, child) =>
            AdminAppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/admin/dashboard',
            builder: (context, state) => AdminDashboardScreen(
              onScheduleTap: () => context.go('/admin/schedule'),
              onPaymentReviewTap: () =>
                  context.go('/admin/bookings?status=pendingVerification'),
            ),
          ),
          GoRoute(
            path: '/admin/bookings',
            builder: (context, state) {
              final status = switch (state.uri.queryParameters['status']) {
                'pendingVerification' => PaymentStatus.pendingVerification,
                'unpaid' => PaymentStatus.unpaid,
                'paid' => PaymentStatus.paid,
                'rejected' => PaymentStatus.rejected,
                'cancelled' => PaymentStatus.cancelled,
                _ => null,
              };
              return AdminBookingsScreen(
                initialStatus: status,
                onBookingSelected: (booking) => context.push(
                  '/admin/bookings/${booking.ref}'
                  '?stage=${booking.current.stage.name}'
                  '&from=${Uri.encodeQueryComponent(state.uri.toString())}',
                ),
                onPaymentSelected: (payment) => context.push(
                  '/admin/bookings/${payment.bookingRef}'
                  '?stage=${payment.stage.name}'
                  '&from=${Uri.encodeQueryComponent(state.uri.toString())}',
                ),
              );
            },
          ),
          GoRoute(
            path: '/admin/customers',
            builder: (context, state) => AdminCustomerScreen(
              onBookingSelected: (booking) => context.go(
                '/admin/customers/${Uri.encodeComponent(booking.customerName)}',
              ),
            ),
          ),
          GoRoute(
            path: '/admin/reviews',
            builder: (context, state) => const AdminReviewsScreen(),
          ),
          GoRoute(
            path: '/admin/settings',
            builder: (context, state) => AdminSettingsScreen(
              onLogout: () {
                auth.signOut();
                context.go('/');
              },
              onSectionSelected: (section) {
                switch (section) {
                  case BusinessManagementSection.packagesAndPrices:
                    context.go('/admin/packages');
                  case BusinessManagementSection.workingHours:
                    context.go('/admin/working-hours');
                  case BusinessManagementSection.offer:
                    context.go('/admin/offers');
                  case BusinessManagementSection.socialMedia:
                    context.go('/admin/social-media');
                }
              },
            ),
          ),
        ],
      ),

      // ---- Admin sub-pages (no bottom nav) ----------------------------------
      GoRoute(
        path: '/admin/working-hours',
        builder: (context, state) => const AdminWorkingHoursScreen(),
      ),
      GoRoute(
        path: '/admin/offers',
        builder: (context, state) => AdminOffersScreen(
          onScheduleNew: () => context.go('/admin/offers/new'),
        ),
      ),
      GoRoute(
        path: '/admin/offers/new',
        builder: (context, state) => AdminOfferDetailScreen(
          onScheduled: () => context.go('/admin/offers'),
        ),
      ),
      GoRoute(
        path: '/admin/social-media',
        builder: (context, state) => AdminSocialMediaScreen(
          onAddLink: () => context.push('/admin/social-media/add'),
        ),
      ),
      GoRoute(
        path: '/admin/social-media/add',
        builder: (context, state) => const AdminAddSocialLinkScreen(),
      ),

      // ---- Customer pages without the bottom navigation --------------------
      GoRoute(
        path: '/customer/packages/:id',
        redirect: (context, state) =>
            packageStore.byId(state.pathParameters['id']!) == null
            ? '/customer/explore'
            : null,
        builder: (context, state) {
          final p = packageStore.byId(state.pathParameters['id']!)!;
          return CustomerPackageDetailScreen(
            package: p,
            onBook: () => context.go(
              '/customer/booking?category=${Uri.encodeComponent(p.category.label)}'
              '&package=${p.id}',
            ),
          );
        },
      ),
      GoRoute(
        path: '/customer/calendar',
        builder: (context, state) => CustomerCalendarScreen(
          initialDate: DateTime.tryParse(
            state.uri.queryParameters['date'] ?? '',
          ),
          hideBookings: !auth.isSignedIn,
          onSeeDetails: (ref) => context.go('/customer/bookings/$ref'),
        ),
      ),
      GoRoute(
        path: '/customer/checkout/summary',
        builder: (context, state) {
          final q = state.uri.queryParameters;
          final pkg = resolvePackage(
            packageStore,
            id: q['package'],
            category: q['category'],
          );
          final when =
              DateTime.tryParse(q['date'] ?? '') ?? DateTime(2026, 12, 12, 17);
          return CustomerSummaryScreen(
            package: pkg,
            when: when,
            style: q['style'],
            location: q['location'] ?? 'Miri',
            locationLatitude: double.tryParse(q['latitude'] ?? ''),
            locationLongitude: double.tryParse(q['longitude'] ?? ''),
            fromPackage: q['package'] != null,
            onContinue: (draft) =>
                context.go('/customer/checkout/payment', extra: draft),
          );
        },
      ),
      GoRoute(
        path: '/customer/checkout/payment',
        redirect: (context, state) =>
            state.extra is BookingDraft ? null : '/customer/home',
        builder: (context, state) {
          final d = state.extra as BookingDraft;
          return CustomerPaymentScreen(
            reference: d.ref,
            amount: d.deposit,
            total: d.total,
            slotDate: d.when,
            timeSlot: timeLabel(d.when),
            slotDuration: Duration(
              minutes: (d.package.durationHours * 60).round(),
            ),
            firstStepLabel: d.fromPackage ? 'Details' : 'Booking',
            onComplete: (method, {receiptBytes, receiptFileName}) {
              final profile = studioRepository.customerSession.currentUser;
              studioRepository.customerBookings.create(
                d,
                method,
                receiptBytes: receiptBytes,
                receiptFileName: receiptFileName,
                customerNameOverride: profile?.name,
                customerEmailOverride: profile?.email,
              );
              context.go('/customer/checkout/done?ref=${d.ref}');
            },
          );
        },
      ),
      GoRoute(
        path: '/customer/checkout/done',
        builder: (context, state) {
          final ref = state.uri.queryParameters['ref'] ?? '';
          final stage = state.uri.queryParameters['stage'] == 'balance'
              ? PaymentStage.balance
              : PaymentStage.deposit;
          return CustomerBookingResultScreen(
            bookingRef: ref,
            stage: stage,
            onViewBooking: () => context.go('/customer/bookings/$ref'),
            onHome: () => context.go('/customer/home'),
          );
        },
      ),
      GoRoute(
        path: '/customer/bookings/:ref',
        builder: (context, state) {
          final ref = state.pathParameters['ref']!;
          return CustomerBookingDetailScreen(
            bookingRef: ref,
            onReupload: () => context.go('/customer/bookings/$ref/reupload'),
            onSwitchToCash: () => context.go('/customer/bookings/$ref/cash'),
            onPayBalance: () => context.go('/customer/bookings/$ref/balance'),
          );
        },
      ),
      GoRoute(
        path: '/customer/bookings/:ref/reupload',
        builder: (context, state) {
          final ref = state.pathParameters['ref']!;
          return CustomerPaymentFixScreen(
            bookingRef: ref,
            mode: PaymentFixMode.reupload,
            onDone: () => context.go('/customer/checkout/done?ref=$ref'),
          );
        },
      ),
      GoRoute(
        path: '/customer/bookings/:ref/cash',
        builder: (context, state) {
          final ref = state.pathParameters['ref']!;
          return CustomerPaymentFixScreen(
            bookingRef: ref,
            mode: PaymentFixMode.cash,
            onDone: () => context.go('/customer/checkout/done?ref=$ref'),
          );
        },
      ),
      GoRoute(
        path: '/customer/bookings/:ref/balance',
        builder: (context, state) {
          final ref = state.pathParameters['ref']!;
          final b = myBookingStore.paymentsOf(ref);
          final amount = b?.balance.amount ?? 0;
          return CustomerPaymentScreen(
            title: 'Balance payment',
            reference: ref,
            amount: amount,
            total: amount,
            completeLabel: 'Complete payment',
            onComplete: (method, {receiptBytes, receiptFileName}) {
              myBookingStore.submitPayment(
                ref,
                PaymentStage.balance,
                method,
                receiptBytes: receiptBytes,
                receiptFileName: receiptFileName,
              );
              context.go('/customer/checkout/done?ref=$ref&stage=balance');
            },
          );
        },
      ),
      GoRoute(
        path: '/customer/saved',
        builder: (context, state) => const CustomerSavedScreen(),
      ),
      GoRoute(
        path: '/customer/legal/:section',
        builder: (context, state) {
          final section = switch (state.pathParameters['section']) {
            'terms' => LegalSection.terms,
            'privacy' => LegalSection.privacy,
            _ => LegalSection.studioPolicy,
          };
          return CustomerLegalScreen(section: section);
        },
      ),
      // ---- Customer shell --------------------------------------------------
      ShellRoute(
        builder: (context, state, child) =>
            CustomerAppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/customer/home',
            builder: (context, state) => const CustomerHomeScreen(),
          ),
          GoRoute(
            path: '/customer/explore',
            builder: (context, state) => const CustomerExploreScreen(),
          ),
          GoRoute(
            path: '/customer/booking',
            builder: (context, state) => CustomerBookingScreen(
              initialSessionType: state.uri.queryParameters['category'],
              packageId: state.uri.queryParameters['package'],
              showMapTiles: enableNetworkMapTiles,
            ),
          ),
          GoRoute(
            path: '/customer/profile',
            builder: (context, state) =>
                CustomerProfileScreen(signedIn: auth.isSignedIn),
          ),
        ],
      ),
    ],
  );
}
