import 'package:flutter/foundation.dart';

import '../../features/admin/models/payment_review.dart';

/// Thrown when a domain rule or state transition is violated.
class DomainRuleException implements Exception {
  const DomainRuleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Lifecycle state of a studio offer computed from its launch/close window.
enum OfferWindowStatus { scheduled, live, ended }

/// Audit log entry for every booking / payment status change.
@immutable
class BookingHistoryEntry {
  const BookingHistoryEntry({
    required this.timestamp,
    required this.actor,
    required this.action,
    this.fromStatus,
    this.toStatus,
    this.note,
  });

  final DateTime timestamp;
  final String actor;
  final String action;
  final PaymentStatus? fromStatus;
  final PaymentStatus? toStatus;
  final String? note;

  Map<String, Object?> toJson() => {
    'timestamp': timestamp.toIso8601String(),
    'actor': actor,
    'action': action,
    'fromStatus': fromStatus?.name,
    'toStatus': toStatus?.name,
    'note': note,
  };

  factory BookingHistoryEntry.fromJson(Map<String, Object?> json) {
    PaymentStatus? parseStatus(Object? raw) {
      if (raw is! String) return null;
      for (final s in PaymentStatus.values) {
        if (s.name == raw) return s;
      }
      return null;
    }

    return BookingHistoryEntry(
      timestamp:
          DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      actor: json['actor'] as String? ?? 'System',
      action: json['action'] as String? ?? 'Updated',
      fromStatus: parseStatus(json['fromStatus']),
      toStatus: parseStatus(json['toStatus']),
      note: json['note'] as String?,
    );
  }
}

/// Centralizes core studio business rules so widgets stay thin.
abstract final class StudioRules {
  /// Studio local timezone offset: Asia/Kuala_Lumpur (UTC+8).
  static const Duration studioUtcOffset = Duration(hours: 8);

  /// Converts a [DateTime] to studio local time (UTC+8) for display.
  static DateTime toStudioLocal(DateTime dt) {
    final utc = dt.isUtc ? dt : dt.toUtc();
    return utc.add(studioUtcOffset);
  }

  /// Converts a studio-local wall-clock [DateTime] to UTC for storage.
  static DateTime toUtcStorage(DateTime studioLocal) {
    if (studioLocal.isUtc) return studioLocal;
    return DateTime.utc(
      studioLocal.year,
      studioLocal.month,
      studioLocal.day,
      studioLocal.hour,
      studioLocal.minute,
      studioLocal.second,
    ).subtract(studioUtcOffset);
  }

  /// Converts RM [double] to integer sen (`100 sen = RM 1`).
  static int toSen(double rm) => (rm * 100).round();

  /// Converts integer sen to RM [double].
  static double fromSen(int sen) => sen / 100.0;

  /// Formats integer sen as `RM 1,200` (or `RM 1,200.50` when non-zero cents).
  static String formatSen(int sen) {
    final whole = sen ~/ 100;
    final cents = (sen.abs() % 100);
    final str = whole.toString();
    final buf = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      if (i > 0 && (str.length - i) % 3 == 0) buf.write(',');
      buf.write(str[i]);
    }
    if (cents == 0) return 'RM $buf';
    return 'RM $buf.${cents.toString().padLeft(2, '0')}';
  }

  /// Unpaid cash deposits are due within 24 hours of booking creation.
  static DateTime depositDueDate(DateTime createdAt) =>
      createdAt.add(const Duration(hours: 24));

  /// Balance is due 7 days (1 week) before the shoot date.
  /// Rejected payments must be re-uploaded or switched within 24 hours.
  static DateTime reuploadDueDate(DateTime rejectedAt) =>
      rejectedAt.add(const Duration(hours: 24));

  /// True once an exact timestamp deadline (e.g., 24-hour window) has passed.
  static bool isTimestampExpired(DateTime deadline, {DateTime? now}) =>
      (now ?? DateTime.now()).isAfter(deadline);

  /// Balance is due 7 days (1 week) before the shoot date.
  static DateTime balanceDueDate(DateTime shootDate) {
    final day = DateTime(shootDate.year, shootDate.month, shootDate.day);
    return day.subtract(const Duration(days: 7));
  }

  /// Integer-sen payment breakdown (avoids floating-point drift).
  ///
  /// Business rule: if an offer/promo is applied, the customer must pay the
  /// full amount immediately with no deposit split.
  static ({int dueNowSen, int balanceSen, bool requiresFullPayment})
  paymentBreakdownSen({
    required int basePriceSen,
    int? offerPriceSen,
    bool hasPromo = false,
  }) {
    final promoActive = hasPromo || offerPriceSen != null;
    final effectiveTotalSen = offerPriceSen ?? basePriceSen;
    if (promoActive) {
      return (
        dueNowSen: effectiveTotalSen,
        balanceSen: 0,
        requiresFullPayment: true,
      );
    }
    final depositSen = (effectiveTotalSen / 2).round();
    return (
      dueNowSen: depositSen,
      balanceSen: effectiveTotalSen - depositSen,
      requiresFullPayment: false,
    );
  }

  /// Calculates how much the customer owes now and at balance time.
  ///
  /// Business rule: if an offer/promo is applied, the customer must pay the
  /// full amount immediately with no deposit split.
  static ({double dueNow, double balance, bool requiresFullPayment})
  paymentBreakdown({
    required double basePrice,
    double? offerPrice,
    bool hasPromo = false,
  }) {
    final res = paymentBreakdownSen(
      basePriceSen: toSen(basePrice),
      offerPriceSen: offerPrice == null ? null : toSen(offerPrice),
      hasPromo: hasPromo,
    );
    return (
      dueNow: fromSen(res.dueNowSen),
      balance: fromSen(res.balanceSen),
      requiresFullPayment: res.requiresFullPayment,
    );
  }

  /// Computes offer status directly from timestamps so it opens and closes
  /// automatically without requiring the admin to reopen the app.
  static OfferWindowStatus offerStatusAt(
    DateTime launches,
    DateTime closes, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    if (current.isBefore(launches)) return OfferWindowStatus.scheduled;
    if (current.isAfter(closes)) return OfferWindowStatus.ended;
    return OfferWindowStatus.live;
  }

  static bool isOfferBookable(
    DateTime launches,
    DateTime closes, {
    DateTime? now,
  }) => offerStatusAt(launches, closes, now: now) == OfferWindowStatus.live;

  /// Enforces valid payment/booking status transitions:
  /// - `unpaid` -> `pendingVerification`, `paid`, `cancelled`, or `rejected` (cash only)
  /// - `pendingVerification` -> `paid` (Confirmed), `rejected`, `cancelled`,
  ///   or `unpaid` (only when admin asks for a new receipt)
  /// - `rejected` -> `pendingVerification` (re-upload), `cancelled`, `unpaid` (switch to cash)
  /// - `paid` -> `cancelled`
  /// - `cancelled` -> (terminal)
  static bool canTransition(
    PaymentStatus from,
    PaymentStatus to, {
    PaymentMethod? method,
    bool allowReuploadRequest = false,
  }) {
    if (from == to) return true;
    return switch (from) {
      PaymentStatus.unpaid =>
        to == PaymentStatus.pendingVerification ||
            (method == PaymentMethod.cash && to == PaymentStatus.rejected) ||
            to == PaymentStatus.paid ||
            to == PaymentStatus.cancelled,
      PaymentStatus.pendingVerification =>
        to == PaymentStatus.paid ||
            to == PaymentStatus.rejected ||
            to == PaymentStatus.cancelled ||
            (allowReuploadRequest && to == PaymentStatus.unpaid),
      PaymentStatus.rejected =>
        to == PaymentStatus.pendingVerification ||
            to == PaymentStatus.unpaid ||
            to == PaymentStatus.cancelled,
      PaymentStatus.paid => to == PaymentStatus.cancelled,
      PaymentStatus.cancelled => false,
    };
  }

  static void assertTransition(
    PaymentStatus from,
    PaymentStatus to, {
    PaymentMethod? method,
    bool allowReuploadRequest = false,
  }) {
    if (!canTransition(
      from,
      to,
      method: method,
      allowReuploadRequest: allowReuploadRequest,
    )) {
      throw DomainRuleException(
        'Cannot change status from ${from.name} to ${to.name}.',
      );
    }
  }

  /// True when payment is still unpaid after the due date has passed.
  static bool isOverdue(
    PaymentStatus status,
    DateTime dueDate, {
    DateTime? now,
  }) {
    if (status != PaymentStatus.unpaid) return false;
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return today.isAfter(dueDay);
  }

  /// True when the shoot is within 7 days (0..7 days from today).
  static bool isWithinSevenDays(DateTime shootDate, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final shootDay = DateTime(shootDate.year, shootDate.month, shootDate.day);
    final diff = shootDay.difference(today).inDays;
    return diff >= 0 && diff <= 7;
  }

  /// True when an exact timestamp deadline (e.g. a 24-hour window) has passed.
  static bool isDeadlinePassed(DateTime deadline, {DateTime? now}) =>
      (now ?? DateTime.now()).isAfter(deadline);
}
