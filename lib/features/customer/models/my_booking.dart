import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/domain/studio_rules.dart';
import '../../admin/models/admin_booking.dart';
import '../../admin/models/payment_review.dart';
import '../../admin/models/studio_package.dart';
import '../shoot.dart' show Shoot;

const _months = [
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
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String shortMonth(DateTime date) => _months[date.month - 1];
String weekdayShort(DateTime date) => _weekdays[date.weekday - 1];
String dayLabel(DateTime date) =>
    '${weekdayShort(date)}, ${date.day} ${shortMonth(date)}';
bool sameDay(DateTime first, DateTime second) =>
    first.year == second.year &&
    first.month == second.month &&
    first.day == second.day;

String timeLabel(DateTime date) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${date.hour < 12 ? 'AM' : 'PM'}';
}

enum CustomerStatus {
  confirmed,
  pendingVerification,
  paymentDue,
  rejected,
  cancelled,
}

PaymentReview customerPayment(AdminBooking booking) {
  if (booking.requiresFullPayment ||
      booking.deposit.status != PaymentStatus.paid) {
    return booking.deposit;
  }
  return booking.balance;
}

CustomerStatus customerStatus(AdminBooking booking) {
  if (booking.deposit.status != PaymentStatus.paid) {
    return switch (booking.deposit.status) {
      PaymentStatus.pendingVerification => CustomerStatus.pendingVerification,
      PaymentStatus.rejected => CustomerStatus.rejected,
      PaymentStatus.cancelled => CustomerStatus.cancelled,
      PaymentStatus.unpaid => CustomerStatus.paymentDue,
      PaymentStatus.paid => CustomerStatus.confirmed,
    };
  }
  return switch (booking.balance.status) {
    PaymentStatus.pendingVerification => CustomerStatus.pendingVerification,
    PaymentStatus.rejected => CustomerStatus.rejected,
    PaymentStatus.cancelled => CustomerStatus.cancelled,
    PaymentStatus.unpaid => CustomerStatus.paymentDue,
    PaymentStatus.paid => CustomerStatus.confirmed,
  };
}

String moneyWithCents(double amount) {
  final whole = amount.floorToDouble();
  final cents = ((amount - whole) * 100).round().toString().padLeft(2, '0');
  return '${formatRm(whole)}.$cents';
}

/// Only a general offer can select an arbitrary visible package.
StudioPackage? resolvePackage(
  PackageStore store, {
  String? id,
  String? category,
}) {
  final label = category?.trim() ?? '';
  final general = label.toLowerCase() == 'all packages';
  final requested = Shoot.fromLabel(label);
  if (requested == null && !general && (label.isNotEmpty || id == null)) {
    return null;
  }
  for (final package in store.packages) {
    if (!package.visible || (id != null && package.id != id)) continue;
    if (requested == null || Shoot.forPackage(package) == requested) {
      return package;
    }
  }
  return null;
}

@immutable
class BookingDraft {
  const BookingDraft({
    required this.ref,
    required this.package,
    required this.when,
    this.note,
    this.style,
    this.location,
    this.locationLatitude,
    this.locationLongitude,
    this.fromPackage = false,
    this.offerPrice,
    this.offerId,
  });

  final String ref;
  final StudioPackage package;
  final DateTime when;
  final String? note;
  final String? style;
  final String? location;
  final double? locationLatitude;
  final double? locationLongitude;
  final bool fromPackage;
  final double? offerPrice;
  final String? offerId;

  bool get hasPromo => offerPrice != null || offerId != null;
  double get total => offerPrice ?? package.price;
  double get deposit => StudioRules.paymentBreakdown(
    basePrice: package.price,
    offerPrice: offerPrice,
    hasPromo: hasPromo,
  ).dueNow;
  double get balance => StudioRules.paymentBreakdown(
    basePrice: package.price,
    offerPrice: offerPrice,
    hasPromo: hasPromo,
  ).balance;
}

@immutable
class MyBooking {
  const MyBooking({
    required this.ref,
    required this.when,
    this.location = '',
    this.locationLatitude,
    this.locationLongitude,
    this.note,
  });

  final String ref;
  final DateTime when;
  final String location;
  final double? locationLatitude;
  final double? locationLongitude;
  final String? note;
}

/// The customer's bookings share payment state with the admin booking store.
class MyBookingStore extends ChangeNotifier {
  MyBookingStore({
    BookingStore? payments,
    List<MyBooking>? initial,
    this.customerName = '',
    this.email = '',
  }) : payments = payments ?? bookingStore,
       _mine = List.of(initial ?? const []) {
    this.payments.addListener(notifyListeners);
  }

  final BookingStore payments;
  final String customerName;
  final String email;
  final List<MyBooking> _mine;

  // Studio scheduling and persistence need all records, including occupied
  // slots belonging to other customers. Customer reads use the scoped view.
  List<MyBooking> get studioBookings => List.unmodifiable(_mine);
  bool Function(AdminBooking)? ownerFilter;

  List<MyBooking> get bookings {
    final result =
        _mine
            .where((b) => ownerFilter == null || paymentsOf(b.ref) != null)
            .toList()
          ..sort((a, b) => a.when.compareTo(b.when));
    return result;
  }

  MyBooking? byRef(String ref) {
    if (ownerFilter != null && paymentsOf(ref) == null) return null;
    return studioBookingByRef(ref);
  }

  MyBooking? studioBookingByRef(String ref) {
    for (final booking in _mine) {
      if (booking.ref == ref) return booking;
    }
    return null;
  }

  void replaceAll(List<MyBooking> bookings) {
    _mine
      ..clear()
      ..addAll(bookings);
    notifyListeners();
  }

  AdminBooking? paymentsOf(String ref) {
    final booking = payments.byRef(ref);
    if (booking == null || ownerFilter?.call(booking) == false) return null;
    return booking;
  }

  /// Removes a booking that could not be saved, from both stores.
  void remove(String ref) {
    _mine.removeWhere((b) => b.ref == ref);
    payments.remove(ref);
    notifyListeners();
  }

  List<MyBooking> on(DateTime day) =>
      bookings.where((booking) => sameDay(booking.when, day)).toList();

  List<MyBooking> get upcoming {
    final now = DateTime.now();
    return bookings.where((booking) {
      final admin = paymentsOf(booking.ref);
      return booking.when.isAfter(now) &&
          admin != null &&
          customerStatus(admin) != CustomerStatus.cancelled;
    }).toList();
  }

  List<MyBooking> historyAt(DateTime now) {
    final result = bookings.where((booking) {
      final admin = paymentsOf(booking.ref);
      final status = admin == null
          ? CustomerStatus.paymentDue
          : customerStatus(admin);
      return booking.when.isBefore(now) || status == CustomerStatus.cancelled;
    }).toList();
    result.sort((a, b) => b.when.compareTo(a.when));
    return result;
  }

  String nextRef(DateTime when) {
    final date =
        '${(when.year % 100).toString().padLeft(2, '0')}'
        '${when.month.toString().padLeft(2, '0')}'
        '${when.day.toString().padLeft(2, '0')}';
    // Each phone only sees its own customer's bookings, so start from a
    // random number to keep references from different customers apart.
    // Firestore still refuses a reference that is already taken.
    var sequence = 100 + _refRandom.nextInt(900);
    String ref;
    do {
      ref = 'BBS-$date-${sequence.toString().padLeft(3, '0')}';
      sequence = sequence >= 999 ? 100 : sequence + 1;
    } while (payments.byRef(ref) != null);
    return ref;
  }

  void create(
    BookingDraft draft,
    PaymentMethod method, {
    Uint8List? receiptBytes,
    String? receiptFileName,
    String? customerNameOverride,
    String? customerPhone,
    String? customerEmailOverride,
    String? customerUid,
  }) {
    final name = customerNameOverride ?? customerName;
    final mail = customerEmailOverride ?? email;
    final now = DateTime.now();
    final due = StudioRules.balanceDueDate(draft.when);
    final hasReceipt = method == PaymentMethod.qrCode && receiptBytes != null;
    final deposit = PaymentReview(
      bookingRef: draft.ref,
      customerName: name,
      email: mail,
      method: method,
      stage: PaymentStage.deposit,
      amount: draft.deposit,
      status: hasReceipt
          ? PaymentStatus.pendingVerification
          : PaymentStatus.unpaid,
      receiptUploadedAt: hasReceipt ? now : null,
      receiptFileName: hasReceipt ? receiptFileName : null,
      receiptBytes: hasReceipt ? receiptBytes : null,
    );

    final balance = PaymentReview(
      bookingRef: draft.ref,
      customerName: name,
      email: mail,
      method: PaymentMethod.cash,
      stage: PaymentStage.balance,
      amount: draft.balance,
      status: draft.hasPromo ? PaymentStatus.paid : PaymentStatus.unpaid,
    );
    final sortKey =
        payments.bookings.fold<int>(
          0,
          (highest, booking) =>
              booking.sortKey > highest ? booking.sortKey : highest,
        ) +
        1;

    _mine.add(
      MyBooking(
        ref: draft.ref,
        when: draft.when,
        note: draft.note,
        location: draft.location?.trim() ?? '',
        locationLatitude: draft.locationLatitude,
        locationLongitude: draft.locationLongitude,
      ),
    );

    payments.add(
      AdminBooking(
        ref: draft.ref,
        customerPhone: customerPhone,
        customerUid: customerUid,
        sessionAt: draft.when,
        customerName: name,
        packageName: draft.package.name,
        total: draft.total,
        dateLabel:
            '${draft.when.day} ${shortMonth(draft.when)} ${draft.when.year}',
        sortKey: sortKey,
        dueKey: due.year * 10000 + due.month * 100 + due.day,
        balanceDue: '${due.day} ${shortMonth(due)}',
        deposit: deposit,
        balance: balance,
        requiresFullPayment: draft.hasPromo,
        history: [
          BookingHistoryEntry(
            timestamp: now,
            actor: name,
            action: draft.hasPromo
                ? 'Booking requested (promo full payment)'
                : 'Booking requested',
            toStatus: deposit.status,
          ),
        ],
      ),
    );
    notifyListeners();
  }

  void submitPayment(
    String ref,
    PaymentStage stage,
    PaymentMethod method, {
    Uint8List? receiptBytes,
    String? receiptFileName,
  }) {
    final booking = paymentsOf(ref);
    if (booking == null) return;
    if (stage == PaymentStage.balance) {
      final canSubmitBalance =
          booking.canPayBalance ||
          (!booking.balanceLocked &&
              !booking.requiresFullPayment &&
              !booking.isCompleted &&
              booking.requiredSen(PaymentStage.balance) > 0 &&
              (booking.balance.status == PaymentStatus.unpaid ||
                  booking.balance.status == PaymentStatus.rejected));
      if (!canSubmitBalance) {
        throw const DomainRuleException('Balance payment is unavailable.');
      }
    }

    final previous = booking.paymentFor(stage);
    final now = DateTime.now();
    final hasReceipt = method == PaymentMethod.qrCode && receiptBytes != null;
    final updated = PaymentReview(
      bookingRef: ref,
      customerName: previous.customerName,
      email: previous.email,
      method: method,
      stage: stage,
      amount: previous.amount,
      status: hasReceipt
          ? PaymentStatus.pendingVerification
          : PaymentStatus.unpaid,
      receiptUploadedAt: hasReceipt ? now : null,
      receiptFileName: hasReceipt ? receiptFileName : null,
      receiptBytes: hasReceipt ? receiptBytes : null,
    );
    payments.replaceBooking(
      booking.withPayment(
        updated,
        historyEntry: BookingHistoryEntry(
          timestamp: now,
          actor: previous.customerName,
          action:
              previous.status == PaymentStatus.rejected &&
                  method == PaymentMethod.cash
              ? 'Customer switched ${stage.name} to cash'
              : 'Customer submitted ${stage.name} payment',
          fromStatus: previous.status,
          toStatus: updated.status,
        ),
      ),
    );
  }

  @override
  void dispose() {
    payments.removeListener(notifyListeners);
    super.dispose();
  }
}

final _refRandom = Random();

final myBookingStore = MyBookingStore();
