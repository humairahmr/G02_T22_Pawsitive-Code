import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/customer_session.dart';
import '../../features/admin/models/admin_booking.dart';
import '../../features/admin/models/payment_review.dart';
import '../../features/admin/models/studio_package.dart';
import '../../features/admin/models/studio_schedule.dart';
import '../../features/customer/models/my_booking.dart';

@immutable
class StudioPromotion {
  const StudioPromotion({
    required this.id,
    required this.title,
    required this.icon,
    required this.startColor,
    this.offer,
    this.visible = true,
  });

  final String id;
  final String title;
  final IconData icon;
  final Color startColor;
  final String? offer;
  final bool visible;

  StudioPromotion copyWith({
    String? title,
    IconData? icon,
    Color? startColor,
    String? offer,
    bool clearOffer = false,
    bool? visible,
  }) {
    return StudioPromotion(
      id: id,
      title: title ?? this.title,
      icon: icon ?? this.icon,
      startColor: startColor ?? this.startColor,
      offer: clearOffer ? null : offer ?? this.offer,
      visible: visible ?? this.visible,
    );
  }
}

class StudioPersistenceException implements Exception {
  const StudioPersistenceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _SlotReservation {
  const _SlotReservation(this.start, this.end);

  final DateTime start;
  final DateTime end;
}

class StudioRepository extends ChangeNotifier {
  StudioRepository({
    BookingStore? bookings,
    PackageStore? packages,
    MyBookingStore? customerBookings,
    CustomerSession? customerSession,
    List<ScheduleEntry>? initialSchedule,
    List<DateTime>? blockedDays,
    List<DateTime>? busyDays,
    List<StudioPromotion>? promotions,
  }) : bookings = bookings ?? bookingStore,
       packages = packages ?? packageStore,
       customerBookings = customerBookings ?? myBookingStore,
       customerSession = customerSession ?? CustomerSession.instance,
       _initialSchedule = List.of(initialSchedule ?? sampleScheduleEntries),
       _blockedDays = (blockedDays ?? sampleBlockedDays.toList())
           .map(_dayOnly)
           .toSet(),
       _busyDays = (busyDays ?? const <DateTime>[]).map(_dayOnly).toSet(),
       _promotions = List.of(promotions ?? _defaultPromotions) {
    this.customerBookings.addListener(_onChanged);
    this.packages.addListener(_onChanged);
    this.customerSession.addListener(_onChanged);
  }

  static const _storageKey = 'studio_repository_v1';
  static const _defaultPromotions = [
    StudioPromotion(
      id: 'timeless',
      title: 'Make it timeless',
      icon: Icons.favorite_outline,
      startColor: Color(0xFF465047),
    ),
    StudioPromotion(
      id: 'story',
      title: 'Every frame tells a story',
      icon: Icons.camera_alt_outlined,
      startColor: Color(0xFF70594A),
    ),
    StudioPromotion(
      id: 'memories',
      title: 'Memories to keep',
      icon: Icons.auto_awesome_outlined,
      startColor: Color(0xFF5C5360),
    ),
  ];
  static final _supportedPromotionIcons = <int, IconData>{
    Icons.favorite_outline.codePoint: Icons.favorite_outline,
    Icons.camera_alt_outlined.codePoint: Icons.camera_alt_outlined,
    Icons.auto_awesome_outlined.codePoint: Icons.auto_awesome_outlined,
    Icons.local_offer_outlined.codePoint: Icons.local_offer_outlined,
  };

  final BookingStore bookings;
  final PackageStore packages;
  final MyBookingStore customerBookings;
  final CustomerSession customerSession;
  final List<ScheduleEntry> _initialSchedule;
  final Set<DateTime> _blockedDays;
  final Set<DateTime> _busyDays;
  final List<StudioPromotion> _promotions;
  final Map<String, _SlotReservation> _reservations = {};

  SharedPreferences? _preferences;
  Future<void> _writeQueue = Future<void>.value();
  Object? _persistenceError;
  bool _isLoading = false;

  static DateTime _dayOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  Object? get persistenceError => _persistenceError;

  Future<void> load() async {
    if (_preferences != null) return;
    _preferences = await SharedPreferences.getInstance();
    final saved = _preferences!.getString(_storageKey);
    if (saved == null) {
      _queuePersistence();
      await flush();
      return;
    }

    final root = _readMap(jsonDecode(saved), 'repository');
    final version = _readInt(root['version'], 'version');
    if (version != 1) {
      throw FormatException('Unsupported studio data version: $version');
    }

    _isLoading = true;
    try {
      bookings.replaceAll(
        _readList(root['bookings'], 'bookings').map(_readAdminBooking).toList(),
      );
      customerBookings.replaceAll(
        _readList(
          root['customerBookings'],
          'customerBookings',
        ).map(_readCustomerBooking).toList(),
      );
      packages.replaceAll(
        _readList(root['packages'], 'packages').map(_readPackage).toList(),
      );
      _replaceDays(_blockedDays, root['blockedDays'], 'blockedDays');
      _replaceDays(_busyDays, root['busyDays'], 'busyDays');
      _promotions
        ..clear()
        ..addAll(
          _readList(root['promotions'], 'promotions').map(_readPromotion),
        );
      customerSession.restoreProfile(_readProfile(root['profile']));
    } finally {
      _isLoading = false;
    }
    notifyListeners();
  }

  Future<void> flush() async {
    if (_preferences == null) return;
    await _writeQueue;
    final error = _persistenceError;
    if (error != null) {
      throw StudioPersistenceException(
        'Could not save local studio data: $error',
      );
    }
  }

  List<DateTime> get blockedDays => List.unmodifiable(_blockedDays);

  List<DateTime> get busyDays => List.unmodifiable(_busyDays);

  List<StudioPromotion> get promotions =>
      List.unmodifiable(_promotions.where((promotion) => promotion.visible));

  List<ScheduleEntry> get scheduleEntries {
    final entries = List.of(_initialSchedule);
    for (final booking in customerBookings.bookings) {
      final adminBooking = customerBookings.paymentsOf(booking.ref);
      if (adminBooking == null) continue;

      final status = customerStatus(adminBooking);
      final index = entries.indexWhere(
        (entry) =>
            entry.bookingRef == null && sameDay(entry.date, booking.when),
      );
      if (status == CustomerStatus.cancelled ||
          status == CustomerStatus.rejected) {
        continue;
      }

      final entry = ScheduleEntry(
        date: booking.when,
        time: status == CustomerStatus.confirmed
            ? timeLabel(booking.when)
            : null,
        sessionType: adminBooking.packageName.split(' ').first,
        client: adminBooking.customerName,
        photographer: 'Miri',
        status: switch (status) {
          CustomerStatus.confirmed => ScheduleStatus.confirmed,
          CustomerStatus.pendingVerification =>
            ScheduleStatus.pendingVerification,
          CustomerStatus.paymentDue => ScheduleStatus.unpaid,
          CustomerStatus.rejected ||
          CustomerStatus.cancelled => ScheduleStatus.unpaid,
        },
        bookingRef: booking.ref,
      );
      if (index == -1) {
        entries.add(entry);
      } else {
        entries[index] = entry;
      }
    }
    return List.unmodifiable(entries);
  }

  bool isBlocked(DateTime date) => _blockedDays.contains(_dayOnly(date));

  bool isBusy(DateTime date) =>
      _busyDays.contains(_dayOnly(date)) ||
      scheduleEntries.any((entry) => sameDay(entry.date, date));

  bool isUnavailable(DateTime date) => isBlocked(date) || isBusy(date);

  bool isSlotAvailable(
    DateTime date,
    String timeSlot, {
    String? excludeBookingRef,
    Duration duration = const Duration(hours: 1),
  }) {
    if (isBlocked(date) || _busyDays.contains(_dayOnly(date))) return false;
    final start = _slotStart(date, timeSlot);
    if (start == null || duration <= Duration.zero) return false;
    final end = start.add(duration);

    for (final booking in customerBookings.bookings) {
      if (booking.ref == excludeBookingRef || !sameDay(booking.when, date)) {
        continue;
      }
      final adminBooking = customerBookings.paymentsOf(booking.ref);
      if (adminBooking == null) continue;
      final status = customerStatus(adminBooking);
      if (status == CustomerStatus.cancelled ||
          status == CustomerStatus.rejected) {
        continue;
      }
      final bookingEnd = booking.when.add(_bookingDuration(adminBooking));
      if (_overlaps(start, end, booking.when, bookingEnd)) return false;
    }

    for (final entry in scheduleEntries) {
      if (entry.bookingRef != null || !sameDay(entry.date, date)) continue;
      if (entry.time == null) return false;
      final entryStart = _slotStart(entry.date, entry.time!);
      if (entryStart != null &&
          _overlaps(
            start,
            end,
            entryStart,
            entryStart.add(const Duration(hours: 1)),
          )) {
        return false;
      }
    }

    for (final reservation in _reservations.entries) {
      if (reservation.key == excludeBookingRef) continue;
      if (_overlaps(
        start,
        end,
        reservation.value.start,
        reservation.value.end,
      )) {
        return false;
      }
    }
    return true;
  }

  bool tryReserveSlot(
    String reservationId,
    DateTime date,
    String timeSlot, {
    Duration duration = const Duration(hours: 1),
    String? excludeBookingRef,
  }) {
    if (!isSlotAvailable(
      date,
      timeSlot,
      duration: duration,
      excludeBookingRef: excludeBookingRef,
    )) {
      return false;
    }
    final start = _slotStart(date, timeSlot);
    if (start == null) return false;
    _reservations[reservationId] = _SlotReservation(start, start.add(duration));
    return true;
  }

  void releaseSlotReservation(String reservationId) {
    _reservations.remove(reservationId);
  }

  void setBookingStatus(String ref, PaymentStatus status) {
    bookings.setStatus(ref, status);
  }

  void cancelBooking(String ref) {
    setBookingStatus(ref, PaymentStatus.cancelled);
  }

  void setBlockedDay(DateTime date, bool blocked) {
    final day = _dayOnly(date);
    final changed = blocked ? _blockedDays.add(day) : _blockedDays.remove(day);
    if (changed) _onChanged();
  }

  void setBusyDay(DateTime date, bool busy) {
    final day = _dayOnly(date);
    final changed = busy ? _busyDays.add(day) : _busyDays.remove(day);
    if (changed) _onChanged();
  }

  void addPromotion(StudioPromotion promotion) {
    _promotions.removeWhere((item) => item.id == promotion.id);
    _promotions.add(promotion);
    _onChanged();
  }

  void updatePromotion(StudioPromotion promotion) {
    final index = _promotions.indexWhere((item) => item.id == promotion.id);
    if (index == -1) return;
    _promotions[index] = promotion;
    _onChanged();
  }

  void setPromotionVisible(String id, bool visible) {
    final index = _promotions.indexWhere((item) => item.id == id);
    if (index == -1) return;
    _promotions[index] = _promotions[index].copyWith(visible: visible);
    _onChanged();
  }

  void _onChanged() {
    notifyListeners();
    if (!_isLoading && _preferences != null) _queuePersistence();
  }

  void _queuePersistence() {
    final preferences = _preferences;
    if (preferences == null) return;
    final snapshot = jsonEncode(_toJson());
    _writeQueue = _writeQueue
        .then((_) async {
          final saved = await preferences.setString(_storageKey, snapshot);
          if (!saved) {
            throw const StudioPersistenceException('Storage write failed');
          }
          _persistenceError = null;
        })
        .catchError((Object error, StackTrace stackTrace) {
          _persistenceError = error;
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              library: 'studio repository persistence',
              context: ErrorDescription('while saving local studio data'),
            ),
          );
          notifyListeners();
        });
  }

  Map<String, Object?> _toJson() => {
    'version': 1,
    'bookings': bookings.bookings.map(_adminBookingToJson).toList(),
    'customerBookings': customerBookings.bookings
        .map(_customerBookingToJson)
        .toList(),
    'packages': packages.packages.map(_packageToJson).toList(),
    'blockedDays': _blockedDays.map((date) => date.toIso8601String()).toList(),
    'busyDays': _busyDays.map((date) => date.toIso8601String()).toList(),
    'promotions': _promotions.map(_promotionToJson).toList(),
    'profile': _profileToJson(customerSession.currentUser),
  };

  static Map<String, Object?> _adminBookingToJson(AdminBooking booking) => {
    'ref': booking.ref,
    'customerName': booking.customerName,
    'packageName': booking.packageName,
    'total': booking.total,
    'dateLabel': booking.dateLabel,
    'sortKey': booking.sortKey,
    'dueKey': booking.dueKey,
    'balanceDue': booking.balanceDue,
    'deposit': _paymentToJson(booking.deposit),
    'balance': _paymentToJson(booking.balance),
  };

  static Map<String, Object?> _paymentToJson(PaymentReview payment) => {
    'bookingRef': payment.bookingRef,
    'customerName': payment.customerName,
    'email': payment.email,
    'method': payment.method.name,
    'stage': payment.stage.name,
    'amount': payment.amount,
    'status': payment.status.name,
    'receiptUploadedAt': payment.receiptUploadedAt?.toIso8601String(),
    'receiptFileName': payment.receiptFileName,
    'receiptBytes': payment.receiptBytes == null
        ? null
        : base64Encode(payment.receiptBytes!),
    'receivedAmount': payment.receivedAmount,
    'receivedAt': payment.receivedAt?.toIso8601String(),
    'rejectionNote': payment.rejectionNote,
  };

  static Map<String, Object?> _customerBookingToJson(MyBooking booking) => {
    'ref': booking.ref,
    'when': booking.when.toIso8601String(),
    'location': booking.location,
    'note': booking.note,
  };

  static Map<String, Object?> _packageToJson(StudioPackage package) => {
    'id': package.id,
    'name': package.name,
    'category': package.category.name,
    'price': package.price,
    'durationHours': package.durationHours,
    'description': package.description,
    'included': package.included,
    'visible': package.visible,
  };

  static Map<String, Object?> _promotionToJson(StudioPromotion promotion) => {
    'id': promotion.id,
    'title': promotion.title,
    'icon': {
      'codePoint': promotion.icon.codePoint,
      'fontFamily': promotion.icon.fontFamily,
      'fontPackage': promotion.icon.fontPackage,
      'matchTextDirection': promotion.icon.matchTextDirection,
    },
    'startColor': promotion.startColor.toARGB32(),
    'offer': promotion.offer,
    'visible': promotion.visible,
  };

  static Map<String, Object?>? _profileToJson(CustomerProfileData? profile) =>
      profile == null
      ? null
      : {
          'name': profile.name,
          'email': profile.email,
          'phone': profile.phone,
          'isSignUp': profile.isSignUp,
        };

  static AdminBooking _readAdminBooking(Object? value) {
    final map = _readMap(value, 'booking');
    return AdminBooking(
      ref: _readString(map['ref'], 'booking.ref'),
      customerName: _readString(map['customerName'], 'booking.customerName'),
      packageName: _readString(map['packageName'], 'booking.packageName'),
      total: _readDouble(map['total'], 'booking.total'),
      dateLabel: _readString(map['dateLabel'], 'booking.dateLabel'),
      sortKey: _readInt(map['sortKey'], 'booking.sortKey'),
      dueKey: _readInt(map['dueKey'], 'booking.dueKey'),
      balanceDue: _readString(map['balanceDue'], 'booking.balanceDue'),
      deposit: _readPayment(map['deposit']),
      balance: _readPayment(map['balance']),
    );
  }

  static PaymentReview _readPayment(Object? value) {
    final map = _readMap(value, 'payment');
    final receiptBytes = _readNullableString(
      map['receiptBytes'],
      'receiptBytes',
    );
    return PaymentReview(
      bookingRef: _readString(map['bookingRef'], 'payment.bookingRef'),
      customerName: _readString(map['customerName'], 'payment.customerName'),
      email: _readString(map['email'], 'payment.email'),
      method: _readEnum(PaymentMethod.values, map['method'], 'payment.method'),
      stage: _readEnum(PaymentStage.values, map['stage'], 'payment.stage'),
      amount: _readDouble(map['amount'], 'payment.amount'),
      status: _readEnum(PaymentStatus.values, map['status'], 'payment.status'),
      receiptUploadedAt: _readNullableDate(
        map['receiptUploadedAt'],
        'receiptUploadedAt',
      ),
      receiptFileName: _readNullableString(
        map['receiptFileName'],
        'receiptFileName',
      ),
      receiptBytes: receiptBytes == null ? null : base64Decode(receiptBytes),
      receivedAmount: _readNullableDouble(
        map['receivedAmount'],
        'receivedAmount',
      ),
      receivedAt: _readNullableDate(map['receivedAt'], 'receivedAt'),
      rejectionNote: _readNullableString(map['rejectionNote'], 'rejectionNote'),
    );
  }

  static MyBooking _readCustomerBooking(Object? value) {
    final map = _readMap(value, 'customerBooking');
    return MyBooking(
      ref: _readString(map['ref'], 'customerBooking.ref'),
      when: _readDate(map['when'], 'customerBooking.when'),
      location: _readString(map['location'], 'customerBooking.location'),
      note: _readNullableString(map['note'], 'customerBooking.note'),
    );
  }

  static StudioPackage _readPackage(Object? value) {
    final map = _readMap(value, 'package');
    return StudioPackage(
      id: _readString(map['id'], 'package.id'),
      name: _readString(map['name'], 'package.name'),
      category: _readEnum(
        PackageCategory.values,
        map['category'],
        'package.category',
      ),
      price: _readDouble(map['price'], 'package.price'),
      durationHours: _readDouble(map['durationHours'], 'package.durationHours'),
      description: _readString(map['description'], 'package.description'),
      included: _readList(
        map['included'],
        'package.included',
      ).map((item) => _readString(item, 'package.included[]')).toList(),
      visible: _readBool(map['visible'], 'package.visible'),
    );
  }

  static StudioPromotion _readPromotion(Object? value) {
    final map = _readMap(value, 'promotion');
    final icon = _readMap(map['icon'], 'promotion.icon');
    return StudioPromotion(
      id: _readString(map['id'], 'promotion.id'),
      title: _readString(map['title'], 'promotion.title'),
      icon:
          _supportedPromotionIcons[_readInt(
            icon['codePoint'],
            'promotion.icon.codePoint',
          )] ??
          Icons.local_offer_outlined,
      startColor: Color(_readInt(map['startColor'], 'promotion.startColor')),
      offer: _readNullableString(map['offer'], 'promotion.offer'),
      visible: _readBool(map['visible'], 'promotion.visible'),
    );
  }

  CustomerProfileData? _readProfile(Object? value) {
    if (value == null) return null;
    final map = _readMap(value, 'profile');
    return CustomerProfileData(
      name: _readNullableString(map['name'], 'profile.name'),
      email: _readNullableString(map['email'], 'profile.email'),
      phone: _readNullableString(map['phone'], 'profile.phone'),
      isSignUp: _readBool(map['isSignUp'], 'profile.isSignUp'),
    );
  }

  void _replaceDays(Set<DateTime> target, Object? value, String field) {
    target
      ..clear()
      ..addAll(
        _readList(value, field).map((item) => _dayOnly(_readDate(item, field))),
      );
  }

  static Map<String, Object?> _readMap(Object? value, String field) {
    if (value is! Map) throw FormatException('$field must be an object');
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw FormatException('$field contains a non-string key');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  static List<Object?> _readList(Object? value, String field) {
    if (value is! List) throw FormatException('$field must be a list');
    return value.cast<Object?>();
  }

  static String _readString(Object? value, String field) {
    if (value is! String) throw FormatException('$field must be a string');
    return value;
  }

  static String? _readNullableString(Object? value, String field) =>
      value == null ? null : _readString(value, field);

  static int _readInt(Object? value, String field) {
    if (value is! num || value.toInt() != value) {
      throw FormatException('$field must be an integer');
    }
    return value.toInt();
  }

  static double _readDouble(Object? value, String field) {
    if (value is! num) throw FormatException('$field must be numeric');
    return value.toDouble();
  }

  static double? _readNullableDouble(Object? value, String field) =>
      value == null ? null : _readDouble(value, field);

  static bool _readBool(Object? value, String field) {
    if (value is! bool) throw FormatException('$field must be a boolean');
    return value;
  }

  static DateTime _readDate(Object? value, String field) {
    final raw = _readString(value, field);
    final date = DateTime.tryParse(raw);
    if (date == null) throw FormatException('$field is not a valid date');
    return date;
  }

  static DateTime? _readNullableDate(Object? value, String field) =>
      value == null ? null : _readDate(value, field);

  static T _readEnum<T extends Enum>(
    List<T> values,
    Object? value,
    String field,
  ) {
    final name = _readString(value, field);
    for (final item in values) {
      if (item.name == name) return item;
    }
    throw FormatException('$field has unknown value "$name"');
  }

  DateTime? _slotStart(DateTime date, String timeSlot) {
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(timeSlot.trim());
    if (match == null) return null;
    final hour12 = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour12 < 1 || hour12 > 12 || minute > 59) return null;
    final period = match.group(3)!.toUpperCase();
    final hour = (hour12 % 12) + (period == 'PM' ? 12 : 0);
    return DateTime(date.year, date.month, date.day, hour, minute);
  }

  Duration _bookingDuration(AdminBooking booking) {
    for (final package in packages.packages) {
      if (package.name == booking.packageName) {
        final minutes = (package.durationHours * 60).round();
        return Duration(minutes: minutes > 0 ? minutes : 1);
      }
    }
    return const Duration(hours: 1);
  }

  static bool _overlaps(
    DateTime firstStart,
    DateTime firstEnd,
    DateTime secondStart,
    DateTime secondEnd,
  ) => firstStart.isBefore(secondEnd) && secondStart.isBefore(firstEnd);

  @override
  void dispose() {
    customerBookings.removeListener(_onChanged);
    packages.removeListener(_onChanged);
    customerSession.removeListener(_onChanged);
    super.dispose();
  }
}

final studioRepository = StudioRepository();
