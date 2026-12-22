import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import 'models/admin_booking.dart';
import 'models/dashboard_summary.dart';

@immutable
class DashboardScheduleItem {
  const DashboardScheduleItem({
    required this.time,
    required this.category,
    required this.client,
  });

  final String time;
  final String category;
  final String client;
}

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({
    super.key,
    this.username = '',
    this.bookings,
    this.now,
    this.onPaymentReviewTap,
    this.onCashToCollectTap,
    this.onScheduleTap,
  });

  final String username;

  /// Bookings to summarise. Defaults to the live studio bookings.
  final List<AdminBooking>? bookings;

  /// The current time (for tests). Defaults to the real clock.
  final DateTime? now;
  final VoidCallback? onPaymentReviewTap;
  final VoidCallback? onCashToCollectTap;
  final VoidCallback? onScheduleTap;

  @override
  Widget build(BuildContext context) {
    if (bookings != null) return _build(context, bookings!);
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) => _build(
        context,
        studioRepository.customerBookings.payments.bookings,
        counts: studioRepository.remoteBookingCounts,
      ),
    );
  }

  static String _greeting(DateTime now) => now.hour < 12
      ? 'Good morning'
      : now.hour < 18
      ? 'Good afternoon'
      : 'Good evening';

  static String _time(DateTime t) {
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final minute = t.minute.toString().padLeft(2, '0');
    return '${hour.toString().padLeft(2, '0')}:$minute ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  static String _money(double amount) {
    final whole = amount.round().toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return 'RM $whole';
  }

  Widget _build(
    BuildContext context,
    List<AdminBooking> bookings, {
    BookingCounts? counts,
  }) {
    final clock = now ?? DateTime.now();
    final summary = DashboardSummary.from(
      bookings,
      clock,
      totalBookings: counts?.total,
      completedBookings: counts?.completed,
    );
    final schedule = [
      for (final s in summary.today)
        DashboardScheduleItem(
          time: _time(s.start),
          category: s.packageName,
          client: s.customerName,
        ),
    ];
    final trimmedUsername = username.trim();
    final avatarLetter = trimmedUsername.isEmpty
        ? '?'
        : trimmedUsername.substring(0, 1).toUpperCase();

    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _DashboardHeader(
              greeting: trimmedUsername.isEmpty
                  ? '${_greeting(clock)}!'
                  : '${_greeting(clock)}, $trimmedUsername!',
              avatarLetter: avatarLetter,
            ),
            const SizedBox(height: 28),
            _MetricsGrid(
              revenue: _money(summary.monthlyRevenue),
              summary: summary,
            ),
            const SizedBox(height: 32),
            Text(
              'Needs attention',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontSize: 30),
            ),
            const SizedBox(height: 14),
            _PaymentAlert(
              title: 'Pending verification',
              detail: summary.paymentsToReview == 0
                  ? 'No payments need review'
                  : summary.paymentsToReview == 1
                  ? '1 payment needs review'
                  : '${summary.paymentsToReview} payments need review',
              onTap: onPaymentReviewTap,
            ),
            if (summary.cashToCollect > 0) ...[
              const SizedBox(height: 12),
              _PaymentAlert(
                title: 'Cash to collect',
                detail: summary.cashToCollect == 1
                    ? '1 cash deposit not collected yet'
                    : '${summary.cashToCollect} cash deposits not collected yet',
                onTap: onCashToCollectTap,
              ),
            ],
            const SizedBox(height: 32),
            Text(
              'Today’s schedule',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontSize: 30),
            ),
            const SizedBox(height: 14),
            _TodaySchedule(schedule: schedule, onTap: onScheduleTap),
          ],
        ),
      ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({required this.greeting, required this.avatarLetter});

  final String greeting;
  final String avatarLetter;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontSize: 17, color: Colors.white),
              ),
              Text(
                'Dashboard',
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontSize: 38),
              ),
            ],
          ),
        ),
        CircleAvatar(
          radius: 34,
          backgroundColor: DesignTokens.studioYellow,
          foregroundColor: DesignTokens.cardText,
          child: Text(
            avatarLetter,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: DesignTokens.cardText,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricsGrid extends StatelessWidget {
  const _MetricsGrid({required this.revenue, required this.summary});

  final String revenue;
  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 980
            ? 4
            : width >= 640
            ? 3
            : 2;
        const spacing = 16.0;
        final tileWidth = (width - spacing * (columns - 1)) / columns;
        final revenueWidth = width < 560 ? width : tileWidth * 2 + spacing;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            _MetricTile(
              key: const ValueKey('dashboard-metric-Monthly revenue'),
              width: revenueWidth,
              value: revenue,
              label: 'Monthly revenue',
              prominent: true,
            ),
            _MetricTile(
              key: const ValueKey('dashboard-metric-Total bookings'),
              width: tileWidth,
              value: '${summary.totalBookings}',
              label: 'Total bookings',
            ),
            _MetricTile(
              key: const ValueKey('dashboard-metric-Pending request'),
              width: tileWidth,
              value: '${summary.pendingRequests}',
              label: 'Pending request',
              color: DesignTokens.alertPink,
            ),
            _MetricTile(
              key: const ValueKey('dashboard-metric-Confirmed'),
              width: tileWidth,
              value: '${summary.confirmed}',
              label: 'Confirmed',
            ),
            _MetricTile(
              key: const ValueKey('dashboard-metric-Completed'),
              width: tileWidth,
              value: '${summary.completed}',
              label: 'Completed',
            ),
          ],
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    super.key,
    required this.width,
    required this.value,
    required this.label,
    this.color = Colors.white,
    this.prominent = false,
  });

  final double width;
  final String value;
  final String label;
  final Color color;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        color: color,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: DesignTokens.cardText,
                  fontSize: prominent ? 32 : 30,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: DesignTokens.cardText, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaymentAlert extends StatelessWidget {
  const _PaymentAlert({
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final String title;
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: DesignTokens.alertPink,
      borderRadius: BorderRadius.circular(32),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(32),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: DesignTokens.cardText,
                size: 26,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: DesignTokens.cardText,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      detail,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: DesignTokens.cardText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right,
                color: DesignTokens.cardText,
                size: 30,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodaySchedule extends StatelessWidget {
  const _TodaySchedule({required this.schedule, required this.onTap});

  final List<DashboardScheduleItem> schedule;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (schedule.isEmpty)
              const Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No sessions today',
                    style: TextStyle(color: Color(0xFF757575)),
                  ),
                ),
              ),
            for (var index = 0; index < schedule.length; index++) ...[
              _ScheduleRow(item: schedule[index]),
              if (index < schedule.length - 1)
                const Divider(height: 20, color: Color(0xFFE6E6E6)),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF757575),
                  padding: EdgeInsets.zero,
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right),
                label: const Text('See full schedule'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleRow extends StatelessWidget {
  const _ScheduleRow({required this.item});

  final DashboardScheduleItem item;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              item.time,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: DesignTokens.cardText),
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.category,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: DesignTokens.cardText,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.client,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: const Color(0xFF757575)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
