import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/auth/admin_audit.dart';
import '../../../core/domain/studio_rules.dart';
import '../../../core/state/save_tracker.dart';
import 'payment_review.dart';

@immutable
class AdminBooking {
  const AdminBooking({
    required this.ref,
    required this.customerName,
    required this.packageName,
    required this.total,
    required this.dateLabel,
    required this.sortKey,
    required this.dueKey,
    required this.balanceDue,
    required this.deposit,
    required this.balance,
    this.customerPhone,
    this.sessionAt,
    this.customerUid,
    this.requiresFullPayment = false,
    this.history = const [],
    this.lastReminderSentAt,
  });

  final String ref;
  final String? customerPhone;
  final DateTime? sessionAt;

  // Older saved bookings only have a human-readable date.
  DateTime? get sessionDate {
    if (sessionAt != null) return sessionAt;
    final parts = dateLabel.trim().split(RegExp(r'\s+'));
    if (parts.length != 3) return null;
    final day = int.tryParse(parts.first);
    final year = int.tryParse(parts.last);
    final month =
        'jan feb mar apr may jun jul aug sep oct nov dec'
            .split(' ')
            .indexOf(parts[1].toLowerCase()) +
        1;
    if (day == null || year == null || month == 0 || day < 1) return null;
    final date = DateTime(year, month, day);
    return date.month == month ? date : null;
  }

  static const completionAction = 'Booking completed';
  bool get isCompleted =>
      history.any((entry) => entry.action == completionAction);

  bool canCompleteAt(DateTime now) {
    final start = sessionDate;
    return isConfirmed && !isCompleted && start != null && !start.isAfter(now);
  }

  int requiredSen(PaymentStage stage) {
    final totalSen = StudioRules.toSen(total);
    final split = StudioRules.paymentBreakdownSen(
      basePriceSen: totalSen,
      hasPromo: requiresFullPayment,
    );
    if (stage == PaymentStage.deposit) return split.dueNowSen;
    if (balanceLocked) return split.balanceSen;
    final paid = StudioRules.toSen(deposit.receivedAmount ?? deposit.amount);
    return (totalSen - paid).clamp(0, totalSen);
  }

  /// When the booking was first created (from the initial history entry).
  DateTime? get createdAt {
    for (final entry in history) {
      if (entry.action.startsWith('Booking requested')) return entry.timestamp;
    }
    return history.isEmpty ? null : history.first.timestamp;
  }

  /// Last calendar day to pay the remaining 50% balance (7 days before shoot).
  DateTime? get balanceDeadlineDate {
    final shoot = sessionDate;
    return shoot == null ? dueDate : StudioRules.balanceDueDate(shoot);
  }

  /// 24-hour window to re-upload/switch after the latest rejection.
  DateTime? get reuploadDeadline {
    DateTime? latest;
    for (final entry in history) {
      if (entry.toStatus == PaymentStatus.rejected &&
          (latest == null || entry.timestamp.isAfter(latest))) {
        latest = entry.timestamp;
      }
    }
    return latest == null ? null : StudioRules.reuploadDueDate(latest);
  }

  bool isCashDepositExpiredAt(DateTime now) {
    if (deposit.method != PaymentMethod.cash ||
        deposit.status != PaymentStatus.unpaid) {
      return false;
    }
    final deadline = cashDepositDeadline;
    return deadline != null &&
        StudioRules.isTimestampExpired(deadline, now: now);
  }

  bool isBalanceExpiredAt(DateTime now) {
    if (requiresFullPayment ||
        deposit.status != PaymentStatus.paid ||
        balance.status != PaymentStatus.unpaid ||
        requiredSen(PaymentStage.balance) <= 0) {
      return false;
    }
    final due = balanceDeadlineDate;
    if (due == null) return false;
    return StudioRules.isOverdue(balance.status, due, now: now);
  }

  bool isExpiredAt(DateTime now) =>
      isCashDepositExpiredAt(now) || isBalanceExpiredAt(now);

  bool canPayBalanceAt(DateTime now) =>
      !balanceLocked &&
      !requiresFullPayment &&
      !isCompleted &&
      !isExpiredAt(now) &&
      requiredSen(PaymentStage.balance) > 0 &&
      (balance.status == PaymentStatus.unpaid ||
          balance.status == PaymentStatus.rejected);

  bool get canPayBalance => canPayBalanceAt(DateTime.now());

  void validatePayment(
    PaymentStage stage,
    PaymentStatus status,
    double? received,
  ) {
    if (isCompleted) {
      throw const DomainRuleException('Booking already completed.');
    }
    if (stage == PaymentStage.balance &&
        (balanceLocked || requiresFullPayment)) {
      throw const DomainRuleException('Balance payment is unavailable.');
    }
    if (status == PaymentStatus.paid &&
        paymentFor(stage).method == PaymentMethod.cash) {
      validateCash(stage, received);
    }
  }

  void validateCash(PaymentStage stage, double? received) {
    final minimum = requiredSen(stage);
    if (received == null ||
        !received.isFinite ||
        received <= 0 ||
        received > total ||
        received != StudioRules.fromSen(StudioRules.toSen(received))) {
      throw DomainRuleException(
        'Enter a valid amount up to ${StudioRules.formatSen(StudioRules.toSen(total))}.',
      );
    }
    if (received < StudioRules.fromSen(minimum)) {
      throw DomainRuleException(
        'Cash received must cover ${StudioRules.formatSen(minimum)}.',
      );
    }
  }

  final String? customerUid;
  final String customerName;
  final String packageName;
  final double total;
  final String dateLabel;

  /// Higher = booked more recently (used by "Newest first").
  final int sortKey;

  /// yyyymmdd of the balance due date (used by "Balance due date").
  final int dueKey;
  final String balanceDue;
  final PaymentReview deposit;
  final PaymentReview balance;
  final bool requiresFullPayment;
  final List<BookingHistoryEntry> history;
  final DateTime? lastReminderSentAt;

  /// Parses [dueKey] (yyyymmdd) into a [DateTime], or null if malformed.
  DateTime? get dueDate {
    final y = dueKey ~/ 10000;
    final m = (dueKey % 10000) ~/ 100;
    final d = dueKey % 100;
    if (y < 2000 || m < 1 || m > 12 || d < 1 || d > 31) return null;
    return DateTime(y, m, d);
  }

  bool isOverdueAt(DateTime now) {
    final due = dueDate;
    if (due == null) return false;
    return StudioRules.isOverdue(current.status, due, now: now);
  }

  /// Timestamp when this booking was first created (from history log).
  DateTime? get bookedAt {
    for (final entry in history) {
      if (entry.action.startsWith('Booking requested')) {
        return entry.timestamp;
      }
    }
    return null;
  }

  /// 24-hour deadline for an unpaid cash deposit, or null if not applicable.
  /// If a customer switched to cash after a rejection, starts from that switch.
  DateTime? get depositCashDueAt {
    if (deposit.status != PaymentStatus.unpaid) return null;
    return cashDepositDeadline;
  }

  /// Keep the original deadline available after an admin rejects cash.
  DateTime? get cashDepositDeadline {
    if (deposit.method != PaymentMethod.cash) return null;
    DateTime? cashSwitchAt;
    for (final entry in history) {
      if (entry.action == 'Customer switched deposit to cash' &&
          (cashSwitchAt == null || entry.timestamp.isAfter(cashSwitchAt))) {
        cashSwitchAt = entry.timestamp;
      }
    }
    final start = cashSwitchAt ?? bookedAt;
    return start == null ? null : StudioRules.depositDueDate(start);
  }

  /// Timestamp of the most recent rejection entry in history.
  DateTime? get latestRejectedAt {
    DateTime? latest;
    for (final entry in history) {
      if (entry.toStatus == PaymentStatus.rejected &&
          (latest == null || entry.timestamp.isAfter(latest))) {
        latest = entry.timestamp;
      }
    }
    return latest;
  }

  /// 24-hour deadline to re-upload/update payment details after a rejection.
  DateTime? get reuploadDueAt {
    final hasRejected =
        deposit.status == PaymentStatus.rejected ||
        balance.status == PaymentStatus.rejected;
    if (!hasRejected) return null;
    final rejectedAt = latestRejectedAt;
    return rejectedAt == null ? null : StudioRules.reuploadDueDate(rejectedAt);
  }

  /// Last calendar day to pay the remaining 50% balance (7 days before shoot).
  DateTime? get balanceDueAt {
    if (requiresFullPayment || balance.amount <= 0) return null;
    final shoot = sessionDate;
    if (shoot != null) return StudioRules.balanceDueDate(shoot);
    return dueDate;
  }

  bool isDepositCashOverdueAt(DateTime now) {
    final deadline = depositCashDueAt;
    return deadline != null && StudioRules.isDeadlinePassed(deadline, now: now);
  }

  bool isBalanceOverdueAt(DateTime now) {
    if (requiresFullPayment ||
        deposit.status != PaymentStatus.paid ||
        balance.status != PaymentStatus.unpaid ||
        balance.amount <= 0) {
      return false;
    }
    final due = balanceDueAt;
    return due != null && StudioRules.isOverdue(balance.status, due, now: now);
  }

  bool isReuploadOverdueAt(DateTime now) {
    final deadline = reuploadDueAt;
    return deadline != null && StudioRules.isDeadlinePassed(deadline, now: now);
  }

  /// The balance can only be handled after the deposit is paid.
  bool get balanceLocked => deposit.status != PaymentStatus.paid;

  /// Paid both deposit and balance (or paid in full on a promo booking).
  bool get isConfirmed =>
      deposit.status == PaymentStatus.paid &&
      (requiresFullPayment || balance.status == PaymentStatus.paid);

  /// The payment the admin should look at next.
  PaymentReview get current =>
      (balanceLocked || requiresFullPayment) ? deposit : balance;

  // A QR rejection can still be corrected on the original booking.
  bool get releasesSlot =>
      deposit.status == PaymentStatus.cancelled ||
      balance.status == PaymentStatus.cancelled ||
      (current.status == PaymentStatus.rejected &&
          current.method == PaymentMethod.cash);

  PaymentReview paymentFor(PaymentStage stage) =>
      stage == PaymentStage.deposit ? deposit : balance;

  AdminBooking withPayment(
    PaymentReview payment, {
    BookingHistoryEntry? historyEntry,
  }) {
    final isDeposit = payment.stage == PaymentStage.deposit;
    var remaining = balance;
    if (isDeposit &&
        payment.status == PaymentStatus.paid &&
        !requiresFullPayment) {
      final outstanding =
          StudioRules.toSen(total) -
          StudioRules.toSen(payment.receivedAmount ?? payment.amount);
      remaining = balance.copyWith(
        amount: StudioRules.fromSen(outstanding),
        status: outstanding == 0 ? PaymentStatus.paid : null,
      );
    }
    return AdminBooking(
      ref: ref,
      customerUid: customerUid,
      customerPhone: customerPhone,
      sessionAt: sessionAt,
      customerName: customerName,
      packageName: packageName,
      total: total,
      dateLabel: dateLabel,
      sortKey: sortKey,
      dueKey: dueKey,
      balanceDue: balanceDue,
      deposit: isDeposit ? payment : deposit,
      balance: isDeposit ? remaining : payment,
      requiresFullPayment: requiresFullPayment,
      history: historyEntry == null ? history : [...history, historyEntry],
      lastReminderSentAt: lastReminderSentAt,
    );
  }

  AdminBooking withHistory(
    BookingHistoryEntry entry, {
    DateTime? lastReminderSentAt,
  }) {
    return AdminBooking(
      ref: ref,
      customerUid: customerUid,
      customerPhone: customerPhone,
      sessionAt: sessionAt,
      customerName: customerName,
      packageName: packageName,
      total: total,
      dateLabel: dateLabel,
      sortKey: sortKey,
      dueKey: dueKey,
      balanceDue: balanceDue,
      deposit: deposit,
      balance: balance,
      requiresFullPayment: requiresFullPayment,
      history: [...history, entry],
      lastReminderSentAt: lastReminderSentAt ?? this.lastReminderSentAt,
    );
  }
}

PaymentReview _pay(
  String ref,
  String name,
  PaymentStage stage,
  PaymentMethod method,
  double amount,
  PaymentStatus status, {
  DateTime? receipt,
  DateTime? receivedAt,
  String? note,
}) {
  return PaymentReview(
    bookingRef: ref,
    customerName: name,
    email: 'xxxxx@gmail.com',
    method: method,
    stage: stage,
    amount: amount,
    status: status,
    receiptUploadedAt: receipt,
    receivedAt: receivedAt,
    receivedAmount: receivedAt == null ? null : amount,
    rejectionNote: note,
  );
}

const _dep = PaymentStage.deposit;
const _bal = PaymentStage.balance;
const _qr = PaymentMethod.qrCode;
const _cash = PaymentMethod.cash;

/// Placeholder data until the real backend exists.
final sampleAdminBookings = <AdminBooking>[
  AdminBooking(
    ref: 'BBS-261212-014',
    customerName: 'Fong',
    packageName: 'Wedding Classic',
    total: 1400,
    dateLabel: '12 Dec 2026',
    sortKey: 5,
    dueKey: 20261205,
    balanceDue: '5 Dec',
    deposit: _pay(
      'BBS-261212-014',
      'Fong',
      _dep,
      _qr,
      700,
      PaymentStatus.pendingVerification,
      receipt: DateTime(2026, 11, 24, 15, 42),
    ),
    balance: _pay(
      'BBS-261212-014',
      'Fong',
      _bal,
      _qr,
      700,
      PaymentStatus.unpaid,
    ),
  ),
  AdminBooking(
    ref: 'BBS-261214-015',
    customerName: 'Siti',
    packageName: 'Maternity Glow',
    total: 650,
    dateLabel: '14 Dec 2026',
    sortKey: 4,
    dueKey: 20261207,
    balanceDue: '7 Dec',
    deposit: _pay(
      'BBS-261214-015',
      'Siti',
      _dep,
      _cash,
      325,
      PaymentStatus.unpaid,
    ),
    balance: _pay(
      'BBS-261214-015',
      'Siti',
      _bal,
      _cash,
      325,
      PaymentStatus.unpaid,
    ),
  ),
  AdminBooking(
    ref: 'BBS-261213-013',
    customerName: 'Ros',
    packageName: 'Graduation Day',
    total: 450,
    dateLabel: '13 Dec 2026',
    sortKey: 3,
    dueKey: 20261206,
    balanceDue: '6 Dec',
    deposit: _pay(
      'BBS-261213-013',
      'Ros',
      _dep,
      _cash,
      225,
      PaymentStatus.rejected,
      note: 'Deposit was not received.',
    ),
    balance: _pay(
      'BBS-261213-013',
      'Ros',
      _bal,
      _cash,
      225,
      PaymentStatus.unpaid,
    ),
  ),
  AdminBooking(
    ref: 'BBS-261219-012',
    customerName: 'Umang',
    packageName: 'Wedding Classic',
    total: 1400,
    dateLabel: '19 Dec 2026',
    sortKey: 2,
    dueKey: 20261212,
    balanceDue: '12 Dec',
    deposit: _pay(
      'BBS-261219-012',
      'Umang',
      _dep,
      _cash,
      420,
      PaymentStatus.paid,
      receivedAt: DateTime(2026, 11, 20, 10, 30),
    ),
    balance: _pay(
      'BBS-261219-012',
      'Umang',
      _bal,
      _cash,
      980,
      PaymentStatus.unpaid,
    ),
  ),
  AdminBooking(
    ref: 'BBS-261220-011',
    customerName: 'Dayang',
    packageName: 'Wedding Classic',
    total: 1400,
    dateLabel: '20 Dec 2026',
    sortKey: 1,
    dueKey: 20261213,
    balanceDue: '13 Dec',
    deposit: _pay(
      'BBS-261220-011',
      'Dayang',
      _dep,
      _qr,
      420,
      PaymentStatus.paid,
      receipt: DateTime(2026, 11, 10, 9, 5),
    ),
    balance: _pay(
      'BBS-261220-011',
      'Dayang',
      _bal,
      _qr,
      980,
      PaymentStatus.paid,
      receipt: DateTime(2026, 12, 6, 14, 20),
    ),
  ),
];

/// Holds all bookings in memory. Replace with real backend calls later.
class BookingStore extends ChangeNotifier {
  BookingStore([List<AdminBooking>? initial])
    : _bookings = List.of(initial ?? const []);

  final List<AdminBooking> _bookings;

  /// Called after an existing booking changes (payment, approval, reminder,
  /// cancellation...), with the version before and after. Used to save the
  /// change to Firestore. New bookings are saved by `createBookingAtomic`.
  FutureOr<void> Function(AdminBooking before, AdminBooking after)? onUpdated;

  final SaveTracker _saves = SaveTracker();

  /// Completes when the server has confirmed the latest change to booking
  /// [ref], and throws if that save failed.
  Future<void> whenSaved(String ref) => _saves.whenSaved(ref);

  void _save(AdminBooking before, AdminBooking after) {
    final onUpdated = this.onUpdated;
    if (onUpdated == null) {
      _saves.clear(after.ref);
      return;
    }
    _saves.track(
      after.ref,
      () => onUpdated(before, after),
      onFailed: () {
        // Show the booking as the server still has it, unless it changed again.
        final i = _bookings.indexWhere((b) => identical(b, after));
        if (i == -1) return;
        _bookings[i] = before;
        notifyListeners();
      },
    );
  }

  List<AdminBooking> get bookings => List.unmodifiable(_bookings);

  /// Customers who paid both deposit and balance.
  List<AdminBooking> get confirmed =>
      _bookings.where((b) => b.isConfirmed).toList();

  /// All bookings except cancelled ones (keeps Admin views uncluttered).
  List<AdminBooking> get activeForAdmin => _bookings
      .where(
        (b) =>
            b.deposit.status != PaymentStatus.cancelled &&
            b.balance.status != PaymentStatus.cancelled,
      )
      .toList();

  AdminBooking? byRef(String ref) {
    for (final b in _bookings) {
      if (b.ref == ref) return b;
    }
    return null;
  }

  /// Resolves a schedule entry to its booking, matching by ref first, then by
  /// client and session type.
  AdminBooking? findForSchedule({
    String? bookingRef,
    required String client,
    required String sessionType,
  }) {
    if (bookingRef != null) {
      final byId = byRef(bookingRef);
      if (byId != null) return byId;
    }
    final clientLower = client.trim().toLowerCase();
    final typeLower = sessionType.trim().toLowerCase();
    AdminBooking? clientMatch;
    for (final b in _bookings) {
      if (b.customerName.trim().toLowerCase() != clientLower) continue;
      if (b.packageName.toLowerCase().contains(typeLower)) return b;
      clientMatch ??= b;
    }
    return clientMatch;
  }

  void add(AdminBooking booking) {
    _bookings.insert(0, booking);
    notifyListeners();
  }

  /// Replaces the whole list, for example with what Firestore sent.
  /// Does not call [onUpdated].
  void replaceAll(List<AdminBooking> bookings) {
    _bookings
      ..clear()
      ..addAll(bookings);
    notifyListeners();
  }

  /// Removes a booking that could not be saved (for example, someone else
  /// took the slot first).
  void remove(String ref) {
    _bookings.removeWhere((b) => b.ref == ref);
    notifyListeners();
  }

  void completeBooking(String ref, DateTime now) {
    final booking = byRef(ref);
    if (booking == null || !booking.canCompleteAt(now)) {
      throw const DomainRuleException(
        'Only fully paid sessions that have started can be completed.',
      );
    }
    replaceBooking(
      booking.withHistory(
        auditEntry(timestamp: now, action: AdminBooking.completionAction),
      ),
    );
  }

  void updatePayment(PaymentReview payment) {
    final i = _bookings.indexWhere((b) => b.ref == payment.bookingRef);
    if (i == -1) return;
    _bookings[i].validatePayment(
      payment.stage,
      payment.status,
      payment.receivedAmount,
    );
    final before = _bookings[i];
    _bookings[i] = _bookings[i].withPayment(
      payment,
      historyEntry: auditEntry(
        timestamp: DateTime.now(),
        action: '${payment.stageLabel} ${payment.status.name}',
        fromStatus: before.paymentFor(payment.stage).status,
        toStatus: payment.status,
        note: payment.rejectionNote,
      ),
    );
    notifyListeners();
    _save(before, _bookings[i]);
  }

  void replaceBooking(AdminBooking updated) {
    final i = _bookings.indexWhere((b) => b.ref == updated.ref);
    if (i == -1) return;
    final before = _bookings[i];
    _bookings[i] = updated;
    notifyListeners();
    _save(before, updated);
  }

  void setStatus(String ref, PaymentStatus status) {
    final i = _bookings.indexWhere((b) => b.ref == ref);
    if (i == -1) return;
    final booking = _bookings[i];
    if (status == PaymentStatus.paid) {
      throw const DomainRuleException('Approve each payment separately.');
    }
    if (booking.isCompleted) {
      throw const DomainRuleException('Booking already completed.');
    }
    _bookings[i] = booking
        .withPayment(booking.deposit.copyWith(status: status))
        .withPayment(booking.balance.copyWith(status: status));
    notifyListeners();
    _save(booking, _bookings[i]);
  }
}

final bookingStore = BookingStore();
