import 'package:flutter/foundation.dart';

import '../../../core/domain/studio_rules.dart';
import 'admin_booking.dart';
import 'payment_review.dart';

/// One session on today's schedule.
@immutable
class DashboardSession {
  const DashboardSession({
    required this.bookingRef,
    required this.start,
    required this.packageName,
    required this.customerName,
  });

  final String bookingRef;
  final DateTime start;
  final String packageName;
  final String customerName;
}

/// The admin dashboard's numbers, worked out from the real bookings.
@immutable
class DashboardSummary {
  const DashboardSummary({
    required this.monthlyRevenue,
    required this.totalBookings,
    required this.pendingRequests,
    required this.paymentsToReview,
    required this.cashToCollect,
    required this.confirmed,
    required this.completed,
    required this.today,
  });

  /// Money received this calendar month (deposits and balances).
  final double monthlyRevenue;

  /// Bookings that are not cancelled.
  final int totalBookings;

  /// New bookings waiting on the studio: a receipt to check, or a cash
  /// deposit to collect.
  final int pendingRequests;

  /// Receipts (deposit or balance) waiting to be approved or rejected.
  final int paymentsToReview;

  /// New bookings whose cash deposit hasn't been collected yet.
  final int cashToCollect;

  /// Fully paid sessions that haven't been marked completed yet.
  final int confirmed;
  final int completed;

  /// Today's sessions, earliest first.
  final List<DashboardSession> today;

  /// [totalBookings] and [completedBookings] override the counts worked out
  /// from [bookings] (which may only be the recent ones).
  factory DashboardSummary.from(
    Iterable<AdminBooking> bookings,
    DateTime now, {
    int? totalBookings,
    int? completedBookings,
  }) {
    var revenueSen = 0;
    var total = 0;
    var pending = 0;
    var toReview = 0;
    var cash = 0;
    var confirmed = 0;
    var completed = 0;
    final today = <DashboardSession>[];

    for (final b in bookings) {
      for (final p in [b.deposit, b.balance]) {
        if (p.status == PaymentStatus.pendingVerification) toReview++;
        if (p.status != PaymentStatus.paid) continue;
        final paidAt = _paidAt(b, p);
        if (paidAt != null &&
            paidAt.year == now.year &&
            paidAt.month == now.month) {
          revenueSen += StudioRules.toSen(p.receivedAmount ?? p.amount);
        }
      }

      final cancelled =
          b.deposit.status == PaymentStatus.cancelled ||
          b.balance.status == PaymentStatus.cancelled;
      if (cancelled) continue;
      total++;

      final current = b.current;
      if (b.isCompleted) {
        completed++;
      } else if (b.isConfirmed) {
        confirmed++;
      } else if (current.status == PaymentStatus.pendingVerification) {
        pending++;
      } else if (current.stage == PaymentStage.deposit &&
          current.method == PaymentMethod.cash &&
          current.status == PaymentStatus.unpaid) {
        pending++;
        cash++;
      }

      final start = b.sessionDate;
      final rejected = current.status == PaymentStatus.rejected;
      if (start != null &&
          !rejected &&
          start.year == now.year &&
          start.month == now.month &&
          start.day == now.day) {
        today.add(
          DashboardSession(
            bookingRef: b.ref,
            start: start,
            packageName: b.packageName,
            customerName: b.customerName,
          ),
        );
      }
    }

    today.sort((a, b) => a.start.compareTo(b.start));
    return DashboardSummary(
      monthlyRevenue: StudioRules.fromSen(revenueSen),
      totalBookings: totalBookings ?? total,
      pendingRequests: pending,
      paymentsToReview: toReview,
      cashToCollect: cash,
      confirmed: confirmed,
      completed: completedBookings ?? completed,
      today: today,
    );
  }

  /// When a payment was received: the admin's recorded date, otherwise the
  /// latest "`<Stage> approved`" entry in the booking history.
  static DateTime? _paidAt(AdminBooking b, PaymentReview p) {
    if (p.receivedAt != null) return p.receivedAt;
    final label = p.stage == PaymentStage.deposit ? 'Deposit' : 'Balance';
    DateTime? latest;
    for (final entry in b.history) {
      if (entry.toStatus == PaymentStatus.paid &&
          entry.action.startsWith(label) &&
          (latest == null || entry.timestamp.isAfter(latest))) {
        latest = entry.timestamp;
      }
    }
    return latest?.toLocal();
  }
}
