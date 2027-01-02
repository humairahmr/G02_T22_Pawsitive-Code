import 'package:flutter/material.dart';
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
import '../../features/customer/customer_payment_screen.dart';
import '../../features/customer/customer_review_screen.dart';
import '../../features/customer/customer_saved_screen.dart';
import '../../features/customer/customer_summary_screen.dart';
import '../../features/customer/models/my_booking.dart';
import '../../features/customer/shoot.dart' show Shoot;
import '../auth/auth_state.dart';
import '../state/studio_repositories.dart' show BookingCreationResult;
import '../state/studio_repository.dart';

export '../auth/auth_state.dart' show authState;

final appRouter = createAppRouter(authState);

GoRouter createAppRouter(
  AuthState auth, {
  String initialLocation = '/',
  DateTime? scheduleInitialDate,
  bool enableNetworkMapTiles = true,
}) {
  String? guardCustomerBooking(BuildContext _, GoRouterState state) {
    final ref = state.pathParameters['ref']!;
    final booking = studioRepository.customerBookings.paymentsOf(ref);
    if (booking == null) return '/customer/home';
    if (booking.customerUid != null &&
        auth.uid != null &&
        booking.customerUid != auth.uid &&
        !auth.isAdmin) {
      return '/customer/home';
    }
    return null;
  }

  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;

      // Admin pages: must be signed in as admin
      final isAdminArea = loc.startsWith('/admin') && loc != '/admin/login';
      if (isAdminArea && !auth.isAdmin) return '/admin/login';

      // Customer-only authenticated pages (prevent Admin from entering checkout)
      final needsCustomerLogin =
          loc.startsWith('/customer/booking') ||
          loc.startsWith('/customer/bookings') ||
          loc.startsWith('/customer/saved') ||
          loc.startsWith('/customer/checkout');
      if (needsCustomerLogin && !auth.isCustomer) {
        if (auth.isAdmin) return '/admin/dashboard';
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
          onSubmit: (form) async {
            await auth.signInAdmin(email: form.email, password: form.password);
            if (context.mounted && auth.isAdmin) {
              context.go('/admin/dashboard');
            }
          },
        ),
      ),
      GoRoute(
        path: '/customer/login',
        builder: (context, state) {
          final rawFrom = state.uri.queryParameters['from'] ?? '';
          final safeFrom = rawFrom.startsWith('/customer/')
              ? rawFrom
              : '/customer/home';
          return CustomerAuthScreen(
            onBack: () => context.go('/customer/home'),
            onSubmit: () {
              auth.signInAs(AuthRole.customer);
              context.go(safeFrom);
            },
          );
        },
      ),

      // ---- Admin pages without the bottom navigation -----------------------
      GoRoute(
        redirect: (_, state) {
          if (state.uri.queryParameters['stage'] != 'balance') return null;
          final booking = studioRepository.bookings.byRef(
            state.pathParameters['ref']!,
          );
          if (booking == null) return '/admin/bookings';
          if (!booking.balanceLocked && !booking.requiresFullPayment) {
            return null;
          }
          return state.uri
              .replace(
                queryParameters: {
                  ...state.uri.queryParameters,
                  'stage': 'deposit',
                },
              )
              .toString();
        },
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
          initialDate: scheduleInitialDate,
          onEntrySelected: (entry) {
            final booking = studioRepository.bookings.findForSchedule(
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
        path: '/admin/customers/:uid',
        builder: (context, state) => AdminClientDetailScreen(
          name: Uri.decodeComponent(state.pathParameters['uid']!),
          customerUid: state.uri.queryParameters['customerUid'],
          onReply: () => context.push('/admin/reviews'),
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
              username: auth.displayName,
              onScheduleTap: () => context.go('/admin/schedule'),
              onPaymentReviewTap: () =>
                  context.go('/admin/bookings?status=pendingVerification'),
              onCashToCollectTap: () => context.go(
                '/admin/bookings?status=unpaid&method=cash&stage=deposit',
              ),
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
              final q = state.uri.queryParameters;
              return AdminBookingsScreen(
                initialStatus: status,
                initialMethod: switch (q['method']) {
                  'cash' => PaymentMethod.cash,
                  'qrCode' => PaymentMethod.qrCode,
                  _ => null,
                },
                initialStage: switch (q['stage']) {
                  'deposit' => PaymentStage.deposit,
                  'balance' => PaymentStage.balance,
                  _ => null,
                },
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
                Uri(
                  pathSegments: [
                    '',
                    'admin',
                    'customers',
                    booking.customerName,
                  ],
                  queryParameters: booking.uid == null
                      ? null
                      : {'customerUid': booking.uid!},
                ).toString(),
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
            packageStore.byId(state.pathParameters['id']!)?.visible != true
            ? '/customer/explore'
            : null,
        builder: (context, state) {
          final p = packageStore.byId(state.pathParameters['id']!)!;
          return CustomerPackageDetailScreen(
            package: p,
            onBook: () => context.go(
              '/customer/booking?category=${Uri.encodeComponent(Shoot.forPackage(p).title)}'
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
          onSeeDetails: (ref) => context.push('/customer/bookings/$ref'),
        ),
      ),
      GoRoute(
        path: '/customer/checkout/summary',
        redirect: (context, state) {
          final when = DateTime.tryParse(
            state.uri.queryParameters['date'] ?? '',
          );
          return when == null ? '/customer/booking' : null;
        },
        builder: (context, state) {
          final q = state.uri.queryParameters;
          final pkg = resolvePackage(
            packageStore,
            id: q['package'],
            category: q['category'],
          );
          if (pkg == null) {
            return _unavailablePackage(context);
          }
          final when = DateTime.parse(q['date']!);
          return CustomerSummaryScreen(
            package: pkg,
            when: when,
            style: q['style'],
            location: (q['location'] ?? '').trim(),
            locationLatitude: double.tryParse(q['latitude'] ?? ''),
            locationLongitude: double.tryParse(q['longitude'] ?? ''),
            fromPackage: q['package'] != null,
            onContinue: (draft) async {
              studioRepository.setActiveBookingDraft(draft);
              final alternative = await context.push<DateTime>(
                '/customer/checkout/payment',
              );
              if (context.mounted && alternative != null) {
                context.pop(alternative);
              }
            },
          );
        },
      ),
      GoRoute(
        path: '/customer/checkout/payment',
        builder: (context, state) {
          final d = studioRepository.activeBookingDraft;
          if (d == null) {
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Session expired',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Please choose your photoshoot date again.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => context.go('/customer/booking'),
                        child: const Text('Back to booking'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          bool stillAvailable() =>
              resolvePackage(
                packageStore,
                id: d.package.id,
                category: Shoot.forPackage(d.package).title,
              ) !=
              null;
          if (!stillAvailable()) return _unavailablePackage(context);
          return CustomerPaymentScreen(
            reference: d.ref,
            amount: d.deposit,
            total: d.total,
            slotDate: d.when,
            timeSlot: timeLabel(d.when),
            slotDuration: d.package.bookingDuration,
            firstStepLabel: d.fromPackage ? 'Details' : 'Booking',
            onComplete: (method, {receiptBytes, receiptFileName}) async {
              if (!identical(d, studioRepository.activeBookingDraft)) {
                return const BookingCreationResult.conflict(
                  message: 'Session expired. Please start your booking again.',
                  alternatives: [],
                );
              }
              if (!stillAvailable()) {
                return const BookingCreationResult.conflict(
                  message: 'This package is no longer available. Choose another photoshoot.',
                  alternatives: [],
                );
              }
              final result = await studioRepository.createBookingAtomic(
                draft: d,
                method: method,
                receiptBytes: receiptBytes,
                receiptFileName: receiptFileName,
              );
              if (result.success && context.mounted) {
                studioRepository.setActiveBookingDraft(null);
                context.go('/customer/checkout/done?ref=${d.ref}');
              }
              return result;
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
        redirect: (context, state) {
          final ref = state.pathParameters['ref']!;
          final booking = studioRepository.customerBookings.paymentsOf(ref);
          if (booking != null &&
              booking.customerUid != null &&
              auth.uid != null &&
              booking.customerUid != auth.uid &&
              !auth.isAdmin) {
            return '/customer/home';
          }
          return null;
        },
        builder: (context, state) {
          final ref = state.pathParameters['ref']!;
          String stageQuery() {
            final booking = studioRepository.customerBookings.paymentsOf(ref);
            if (booking == null) return '';
            return customerPayment(booking).stage == PaymentStage.balance
                ? '?stage=balance'
                : '';
          }

          return CustomerBookingDetailScreen(
            bookingRef: ref,
            onReupload: () =>
                context.push('/customer/bookings/$ref/reupload${stageQuery()}'),
            onSwitchToCash: () =>
                context.push('/customer/bookings/$ref/cash${stageQuery()}'),
            onPayBalance: () => context.push('/customer/bookings/$ref/balance'),
          );
        },
      ),
      GoRoute(
        path: '/customer/bookings/:ref/reupload',
        redirect: guardCustomerBooking,
        builder: (context, state) => _buildRetryPaymentScreen(
          context,
          state,
          initialMethod: PaymentMethod.qrCode,
        ),
      ),
      GoRoute(
        path: '/customer/bookings/:ref/cash',
        redirect: guardCustomerBooking,
        builder: (context, state) => _buildRetryPaymentScreen(
          context,
          state,
          initialMethod: PaymentMethod.cash,
        ),
      ),
      GoRoute(
        redirect: (_, state) {
          final ref = state.pathParameters['ref']!;
          final booking = studioRepository.customerBookings.paymentsOf(ref);
          if (booking == null ||
              (booking.customerUid != null &&
                  booking.customerUid != auth.uid)) {
            return '/customer/home';
          }
          final eligible =
              booking.canPayBalance ||
              (!booking.balanceLocked &&
                  !booking.requiresFullPayment &&
                  !booking.isCompleted &&
                  booking.requiredSen(PaymentStage.balance) > 0 &&
                  (booking.balance.status == PaymentStatus.unpaid ||
                      booking.balance.status == PaymentStatus.rejected));
          if (studioRepository.customerBookings.paymentsOf(ref) == null ||
              !eligible) {
            return '/customer/bookings/$ref';
          }
          return null;
        },
        path: '/customer/bookings/:ref/balance',
        builder: (context, state) {
          final ref = state.pathParameters['ref']!;
          final payments = studioRepository.customerBookings.paymentsOf(ref);
          if (payments == null) {
            return const Scaffold(
              body: Center(child: Text('Booking not found')),
            );
          }
          final amount = payments.requiredSen(PaymentStage.balance) / 100;
          return CustomerPaymentScreen(
            title: 'Balance payment',
            dueDate: payments.balanceDueAt,
            reference: ref,
            amount: amount,
            total: amount,
            completeLabel: 'Complete payment',
            onComplete: (method, {receiptBytes, receiptFileName}) async {
              studioRepository.customerBookings.submitPayment(
                ref,
                PaymentStage.balance,
                method,
                receiptBytes: receiptBytes,
                receiptFileName: receiptFileName,
              );
              if (context.mounted) {
                context.go('/customer/checkout/done?ref=$ref&stage=balance');
              }
              return null;
            },
          );
        },
      ),

      GoRoute(
        path: '/customer/bookings/:ref/review',
        redirect: guardCustomerBooking,
        builder: (context, state) =>
            CustomerReviewScreen(bookingRef: state.pathParameters['ref']!),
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

Widget _unavailablePackage(BuildContext context) {
  return Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This package is unavailable. Please choose another photoshoot.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/customer/booking'),
              child: const Text('Back to booking'),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildRetryPaymentScreen(
  BuildContext context,
  GoRouterState state, {
  required PaymentMethod initialMethod,
}) {
  final ref = state.pathParameters['ref']!;
  final booking = studioRepository.customerBookings.paymentsOf(ref);
  if (booking == null) {
    return const Scaffold(body: Center(child: Text('Booking not found')));
  }
  final stage = state.uri.queryParameters['stage'] == 'balance'
      ? PaymentStage.balance
      : customerPayment(booking).stage;
  final isBalance = stage == PaymentStage.balance;
  final payment = booking.paymentFor(stage);
  final stageParam = isBalance ? '&stage=balance' : '';

  return CustomerPaymentScreen(
    title: 'Payment',
    reference: ref,
    amount: payment.amount,
    total: booking.total,
    isBalance: isBalance,
    initialMethod: initialMethod,
    completeLabel: 'Confirm payment',
    fallbackLocation: '/customer/bookings/$ref',
    dueDate: isBalance ? booking.balanceDueAt : null,
    onComplete: (method, {receiptBytes, receiptFileName}) async {
      studioRepository.customerBookings.submitPayment(
        ref,
        stage,
        method,
        receiptBytes: receiptBytes,
        receiptFileName: receiptFileName,
      );
      if (context.mounted) {
        context.go('/customer/checkout/done?ref=$ref$stageParam');
      }
      return null;
    },
  );
}
