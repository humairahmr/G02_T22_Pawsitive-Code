import 'package:flutter/foundation.dart';

import '../../../core/domain/studio_rules.dart';
import '../../admin/models/admin_booking.dart';
import '../../admin/models/payment_review.dart';
import '../../admin/models/studio_package.dart';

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

String shortMonth(DateTime d) => _months[d.month - 1];
String weekdayShort(DateTime d) => _weekdays[d.weekday - 1];
String dayLabel(DateTime d) => '${weekdayShort(d)}, ${d.day} ${shortMonth(d)}';
bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String timeLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

enum CustomerStatus {
  confirmed,
  pendingVerification,
  paymentDue,
  rejected,
  cancelled,
}

/// The payment the customer needs to deal with next.
PaymentReview customerPayment(AdminBooking b) =>
    b.deposit.status != PaymentStatus.paid ? b.deposit : b.balance;

/// Confirmed only after the admin has approved the deposit.
CustomerStatus customerStatus(AdminBooking b) {
  if (b.deposit.status != PaymentStatus.paid) {
    switch (b.deposit.status) {
      case PaymentStatus.pendingVerification:
        return CustomerStatus.pendingVerification;
      case PaymentStatus.rejected:
        return CustomerStatus.rejected;
      case PaymentStatus.cancelled:
        return CustomerStatus.cancelled;
      case PaymentStatus.unpaid:
      case PaymentStatus.paid:
        return CustomerStatus.paymentDue;
    }
  }
  switch (b.balance.status) {
    case PaymentStatus.pendingVerification:
      return CustomerStatus.pendingVerification;
    case PaymentStatus.rejected:
      return CustomerStatus.rejected;
    default:
      return CustomerStatus.confirmed;
  }
}

String moneyWithCents(double amount) {
  final whole = amount.floorToDouble();
  final cents = ((amount - whole) * 100).round().toString().padLeft(2, '0');
  return '${formatRm(whole)}.$cents';
}

/// Picks the package from an id, or the first visible one in a category.
StudioPackage resolvePackage(
  PackageStore store, {
  String? id,
  String? category,
}) {
  final byId = id == null ? null : store.byId(id);
  if (byId != null) return byId;
  final c = (category ?? '').toLowerCase();
  final visible = store.packages.where((p) => p.visible).toList();
  for (final p in visible) {
    final label = p.category.label.toLowerCase();
    if (label == c ||
        (c == 'convocation' && p.category == PackageCategory.graduation)) {
      return p;
    }
  }
  return visible.isNotEmpty ? visible.first : store.packages.first;
}

/// A booking being created (before the first payment is made).
@immutable
class BookingDraft {
  const BookingDraft({
    required this.ref,
    required this.package,
    required this.when,
    this.note,
    this.style,
    this.fromPackage = false,
    this.offerPrice,
    this.offerId,
  });

  final String ref;
  final StudioPackage package;
  final DateTime when;
  final String? note;
  final String? style;

  /// true = came from Explore (steps: Details, Summary, Payment).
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
    this.location = 'Miri',
    this.note,
  });

  final String ref;
  final DateTime when;
  final String location;
  final String? note;
}

final List<MyBooking> _seedBookings = [
  MyBooking(ref: 'BBS-261212-014', when: DateTime(2026, 12, 12, 17)),
  MyBooking(ref: 'BBS-261213-013', when: DateTime(2026, 12, 13, 8)),
  MyBooking(ref: 'BBS-261214-015', when: DateTime(2026, 12, 14, 10)),
  MyBooking(ref: 'BBS-261219-012', when: DateTime(2026, 12, 19, 9)),
  MyBooking(ref: 'BBS-261220-011', when: DateTime(2026, 12, 20, 11)),
];

/// The signed-in customer's bookings. Payments live in [BookingStore] so the
/// admin and the customer always see the same status.
class MyBookingStore extends ChangeNotifier {
  MyBookingStore({
    BookingStore? payments,
    List<MyBooking>? initial,
    this.customerName = 'Fong',
    this.email = 'xxxxx@gmail.com',
  }) : payments = payments ?? bookingStore,
       _mine = List.of(initial ?? _seedBookings) {
    this.payments.addListener(notifyListeners);
  }

  final BookingStore payments;
  final String customerName; // TODO: take from the signed-in account
  final String email;
  final List<MyBooking> _mine;

  List<MyBooking> get bookings {
    final list = [..._mine]..sort((a, b) => a.when.compareTo(b.when));
    return list;
  }

  MyBooking? byRef(String ref) {
    for (final b in _mine) {
      if (b.ref == ref) return b;
    }
    return null;
  }

  void replaceAll(List<MyBooking> bookings) {
    _mine
      ..clear()
      ..addAll(bookings);
    notifyListeners();
  }

  AdminBooking? paymentsOf(String ref) => payments.byRef(ref);

  List<MyBooking> on(DateTime day) =>
      bookings.where((b) => sameDay(b.when, day)).toList();

  List<MyBooking> get upcoming {
    final now = DateTime.now();
    return bookings.where((b) {
      final a = paymentsOf(b.ref);
      return b.when.isAfter(now) &&
          a != null &&
          customerStatus(a) != CustomerStatus.cancelled;
    }).toList();
  }

  List<MyBooking> historyAt(DateTime now) {
    final history = bookings.where((booking) {
      final adminBooking = paymentsOf(booking.ref);
      final status = adminBooking == null
          ? CustomerStatus.paymentDue
          : customerStatus(adminBooking);
      return booking.when.isBefore(now) || status == CustomerStatus.cancelled;
    }).toList();
    history.sort((a, b) => b.when.compareTo(a.when));
    return history;
  }

  String nextRef(DateTime when) {
    final yy = (when.year % 100).toString().padLeft(2, '0');
    final mm = when.month.toString().padLeft(2, '0');
    final dd = when.day.toString().padLeft(2, '0');
    var n = payments.bookings.length + 10;
    String ref;
    do {
      ref = 'BBS-$yy$mm$dd-${n.toString().padLeft(3, '0')}';
      n++;
    } while (payments.byRef(ref) != null);
    return ref;
  }

  /// Saves the booking after the first (deposit or full promo) payment is chosen.
  void create(
    BookingDraft d,
    PaymentMethod method, {
    Uint8List? receiptBytes,
    String? receiptFileName,
    String? customerNameOverride,
    String? customerEmailOverride,
  }) {
    final qr = method == PaymentMethod.qrCode;
    final due = StudioRules.depositDueDate(d.when);
    final name = (customerNameOverride != null &&
            customerNameOverride.trim().isNotEmpty)
        ? customerNameOverride.trim()
        : customerName;
    final mail = (customerEmailOverride != null &&
            customerEmailOverride.trim().isNotEmpty)
        ? customerEmailOverride.trim()
        : email;
    final deposit = PaymentReview(
      bookingRef: d.ref,
      customerName: name,
      email: mail,
      method: method,
      stage: PaymentStage.deposit,
      amount: d.deposit,
      status: qr ? PaymentStatus.pendingVerification : PaymentStatus.unpaid,
      receiptUploadedAt: qr ? DateTime.now() : null,
      receiptFileName: qr ? receiptFileName : null,
      receiptBytes: qr ? receiptBytes : null,
    );
    final balance = PaymentReview(
      bookingRef: d.ref,
      customerName: name,
      email: mail,
      method: PaymentMethod.qrCode,
      stage: PaymentStage.balance,
      amount: d.balance,
      status: d.hasPromo ? PaymentStatus.paid : PaymentStatus.unpaid,
    );
    final sortKey =
        payments.bookings.fold<int>(
          0,
          (m, b) => b.sortKey > m ? b.sortKey : m,
        ) +
        1;

    _mine.add(MyBooking(ref: d.ref, when: d.when, note: d.note));
    payments.add(
      AdminBooking(
        ref: d.ref,
        customerName: name,
        packageName: d.package.name,
        total: d.total,
        dateLabel: '${d.when.day} ${shortMonth(d.when)} ${d.when.year}',
        sortKey: sortKey,
        dueKey: due.year * 10000 + due.month * 100 + due.day,
        balanceDue: '${due.day} ${shortMonth(due)}',
        deposit: deposit,
        balance: balance,
        requiresFullPayment: d.hasPromo,
        history: [
          BookingHistoryEntry(
            timestamp: DateTime.now(),
            actor: name,
            action: d.hasPromo
                ? 'Booking requested (promo full payment)'
                : 'Booking requested',
            toStatus: deposit.status,
          ),
        ],
      ),
    );
    notifyListeners();
  }

  /// Re-upload / switch to cash / pay the balance.
  void submitPayment(
    String ref,
    PaymentStage stage,
    PaymentMethod method, {
    Uint8List? receiptBytes,
    String? receiptFileName,
  }) {
    final b = payments.byRef(ref);
    if (b == null) return;
    final qr = method == PaymentMethod.qrCode;
    payments.updatePayment(
      b
          .paymentFor(stage)
          .copyWith(
            method: method,
            status: qr
                ? PaymentStatus.pendingVerification
                : PaymentStatus.unpaid,
            receiptUploadedAt: qr ? DateTime.now() : null,
            receiptFileName: receiptFileName,
            receiptBytes: receiptBytes,
            clearReceipt: !qr,
          ),
    );
  }

  @override
  void dispose() {
    payments.removeListener(notifyListeners);
    super.dispose();
  }
}

final myBookingStore = MyBookingStore();
