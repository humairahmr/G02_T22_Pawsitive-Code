import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/customer_session.dart';
import '../../core/domain/studio_rules.dart';
import '../../features/admin/admin_offers_screen.dart';
import '../../features/admin/admin_schedule_screen.dart';
import '../../features/admin/admin_social_media_screen.dart';
import '../../features/admin/admin_working_hours_screen.dart';
import '../../features/admin/models/admin_booking.dart';
import '../../features/admin/models/payment_review.dart';
import '../../features/admin/models/studio_package.dart';
import '../../features/customer/models/my_booking.dart';
import 'studio_repositories.dart';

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

/// A time slot held by a booking, as stored in Firestore `slotLocks`.
@immutable
class RemoteSlotLock {
  const RemoteSlotLock({
    required this.bookingRef,
    required this.start,
    required this.end,
  });

  final String bookingRef;
  final DateTime start;
  final DateTime end;
}

/// Booking totals counted in Firestore (for the admin dashboard), which
/// include older bookings the phone doesn't keep.
@immutable
class BookingCounts {
  const BookingCounts({required this.total, required this.completed});

  /// All bookings that aren't cancelled.
  final int total;
  final int completed;
}

class StudioRepository extends ChangeNotifier
    implements
        BookingRepository,
        PackageRepository,
        OfferRepository,
        ScheduleRepository,
        ProfileRepository,
        SocialRepository {
  /// Controls whether demo seed data is loaded on a fresh install.
  /// Only enabled in debug/test mode so production builds never load demo seeds.
  static bool enableDemoSeedData = kDebugMode;

  StudioRepository({
    BookingStore? bookings,
    PackageStore? packages,
    MyBookingStore? customerBookings,
    CustomerSession? customerSession,
    WorkingHoursStore? workingHours,
    OfferStore? offerStore,
    SocialLinkStore? socialLinkStore,
    StudioContactDetails? studioContact,
    this.defaultPhotographer = 'Studio Photographer',
    List<ScheduleEntry>? initialSchedule,
    List<DateTime>? blockedDays,
    List<DateTime>? busyDays,
    List<StudioPromotion>? promotions,
  }) : bookings = bookings ?? bookingStore,
       packages = packages ?? packageStore,
       customerBookings = customerBookings ?? myBookingStore,
       customerSession = customerSession ?? CustomerSession.instance,
       _workingHours = workingHours ?? WorkingHoursStore.instance,
       _offerStore = offerStore ?? OfferStore.instance,
       _socialLinkStore = socialLinkStore ?? SocialLinkStore.instance,
       _studioContact =
           studioContact ??
           const StudioContactDetails(
             studioName: 'Blackbox Studio',
             phone: '+60 12-345 6789',
             email: 'studio@blackbox.my',
             whatsapp: '+60 12-345 6789',
           ),
       _initialSchedule = List.of(
         initialSchedule ??
             (enableDemoSeedData ? sampleScheduleEntries : const []),
       ),
       _blockedDays =
           (blockedDays ??
                   (enableDemoSeedData
                       ? sampleBlockedDays.toList()
                       : const <DateTime>[]))
               .map(_dayOnly)
               .toSet(),
       _busyDays = (busyDays ?? const <DateTime>[]).map(_dayOnly).toSet(),
       _promotions = List.of(promotions ?? _defaultPromotions) {
    _rememberBookingDurations();
    this.bookings.addListener(_onBookingDataChanged);
    this.customerBookings.addListener(_onChanged);
    this.packages.addListener(_onBookingDataChanged);
    this.customerSession.addListener(_onSessionChanged);
    if (customerSession != null ||
        identical(this.customerBookings, myBookingStore)) {
      this.customerBookings.ownerFilter = _ownsBooking;
    }
    _syncOwner();
    _workingHours.addListener(_onWorkingHoursChanged);
    _offerStore.addListener(_onChanged);
    _socialLinkStore.addListener(_onChanged);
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

  @override
  final BookingStore bookings;
  @override
  final PackageStore packages;
  @override
  final MyBookingStore customerBookings;
  @override
  final CustomerSession customerSession;
  final WorkingHoursStore _workingHours;
  final OfferStore _offerStore;
  final SocialLinkStore _socialLinkStore;
  final String defaultPhotographer;
  StudioContactDetails _studioContact;
  final List<ScheduleEntry> _initialSchedule;
  final Set<DateTime> _blockedDays;
  final Set<DateTime> _busyDays;
  final List<StudioPromotion> _promotions;
  final Set<String> _savedPackageIds = {};
  final Set<String> _savedOfferIds = {};
  final Map<String, _SlotReservation> _reservations = {};
  final Map<String, int> _bookingDurationMinutes = {};
  final Set<String> _pendingBookingRefs = {};

  /// Saves a new booking to Firestore. Returns null when it worked, or a
  /// message when the slot was taken on another phone. Set by
  /// `FirestoreBookingSync`; null when Firebase isn't running.
  Future<String?> Function(String bookingRef, Duration duration)?
  remoteCreateBooking;

  /// Only available during an authenticated admin session.
  Future<bool> Function({String? uid, String? ref})? loadHistory;
  Future<DateTime?> Function(String uid)? firstBookingDate;

  /// Time slots other customers have booked (from Firestore `slotLocks`).
  /// A customer's phone can't read other customers' bookings, so this is how
  /// it knows a slot is taken.
  List<RemoteSlotLock> _remoteLocks = const [];

  /// Slot locks from Firestore that this phone currently knows about.
  List<RemoteSlotLock> get remoteSlotLocks => _remoteLocks;

  BookingCounts? _remoteCounts;

  /// Totals from Firestore, or null when not signed in as admin.
  BookingCounts? get remoteBookingCounts => _remoteCounts;

  void setRemoteBookingCounts(BookingCounts? counts) {
    _remoteCounts = counts;
    notifyListeners();
  }

  void setRemoteSlotLocks(List<RemoteSlotLock> locks) {
    _remoteLocks = List.unmodifiable(locks);
    if (!_isLoading && _rememberBookingDurations()) _queuePersistence();
    notifyListeners();
  }

  String? _owner;
  void _syncOwner() {
    final session = customerSession;
    final uid = session.uid;
    final email = session.loginEmail;
    final key = uid ?? email;
    if (!session.isAuthenticated || key != _owner) {
      _activeBookingDraft = null;
      _reservations.clear();
    }
    _owner = key;
    if (key != null) customerBookings.ownerFilter = _ownsBooking;
  }

  bool _ownsBooking(AdminBooking booking) {
    final session = customerSession;
    if (!session.isAuthenticated) return false;
    // Never use a profile email to claim a Firebase-owned booking.
    if (session.uid != null || booking.customerUid != null) {
      return session.uid != null && booking.customerUid == session.uid;
    }
    return session.loginEmail != null &&
        booking.deposit.email.trim().toLowerCase() == session.loginEmail;
  }

  void _onSessionChanged() {
    _syncOwner();
    _onChanged();
  }

  BookingDraft? _activeBookingDraft;

  BookingDraft? get activeBookingDraft => _activeBookingDraft;

  void setActiveBookingDraft(BookingDraft? draft) {
    _activeBookingDraft = draft;
  }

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
      _isLoading = true;
      try {
        _workingHours.replaceAll(_workingHours.days.toList(), _blockedDays);
      } finally {
        _isLoading = false;
      }
      _queuePersistence();
      await flush();
      return;
    }

    final root = _readMap(jsonDecode(saved), 'repository');
    final version = _readInt(root['version'], 'version');
    if (version != 1 && version != 2) {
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
      _bookingDurationMinutes.clear();
      final savedDurations = root['bookingDurationMinutes'];
      if (savedDurations is Map) {
        for (final entry in savedDurations.entries) {
          final ref = entry.key;
          final minutes = entry.value;
          if (ref is String && minutes is int && minutes > 0) {
            _bookingDurationMinutes[ref] = minutes;
          }
        }
      }
      _rememberBookingDurations();
      _replaceDays(_blockedDays, root['blockedDays'], 'blockedDays');
      _replaceDays(_busyDays, root['busyDays'], 'busyDays');
      _promotions
        ..clear()
        ..addAll(
          _readList(root['promotions'], 'promotions').map(_readPromotion),
        );
      customerSession.restoreProfile(_readProfile(root['profile']));

      if (version >= 2) {
        if (root['workingHours'] is List) {
          final days = _readList(
            root['workingHours'],
            'workingHours',
          ).map((item) => DaySchedule.fromJson(_readMap(item, 'day'))).toList();
          _workingHours.replaceAll(days, _blockedDays);
        }
        if (root['offers'] is List) {
          _offerStore.replaceAll(
            _readList(root['offers'], 'offers')
                .map((item) => StudioOffer.fromJson(_readMap(item, 'offer')))
                .toList(),
          );
        }
        if (root['socialLinks'] is List) {
          _socialLinkStore.replaceAll(
            _readList(root['socialLinks'], 'socialLinks')
                .map(
                  (item) => SocialLink.fromJson(_readMap(item, 'socialLink')),
                )
                .toList(),
          );
        }
        if (root['studioContact'] is Map) {
          final c = _readMap(root['studioContact'], 'studioContact');
          _studioContact = StudioContactDetails(
            studioName: c['studioName'] as String? ?? 'Blackbox Studio',
            phone: c['phone'] as String? ?? '+60 12-345 6789',
            email: c['email'] as String? ?? 'studio@blackbox.my',
            whatsapp: c['whatsapp'] as String? ?? '+60 12-345 6789',
          );
        }
        if (root['savedPackageIds'] is List) {
          _savedPackageIds
            ..clear()
            ..addAll(
              _readList(
                root['savedPackageIds'],
                'savedPackageIds',
              ).map((item) => _readString(item, 'savedPackageIds[]')),
            );
        }
        if (root['savedOfferIds'] is List) {
          _savedOfferIds
            ..clear()
            ..addAll(
              _readList(
                root['savedOfferIds'],
                'savedOfferIds',
              ).map((item) => _readString(item, 'savedOfferIds[]')),
            );
        }
      }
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

  @override
  List<DaySchedule> get workingDays => _workingHours.days;

  @override
  List<DateTime> get blockedDays => List.unmodifiable(_blockedDays);

  @override
  List<DateTime> get busyDays => List.unmodifiable(_busyDays);

  @override
  List<StudioPackage> get visiblePackages =>
      List.unmodifiable(packages.packages.where((p) => p.visible));

  List<StudioPromotion> get promotions =>
      List.unmodifiable(_promotions.where((promotion) => promotion.visible));

  @override
  List<StudioOffer> get offers => _offerStore.all;

  @override
  List<StudioOffer> get liveOffers {
    final now = DateTime.now();
    return List.unmodifiable(_offerStore.all.where((o) => o.isLiveAt(now)));
  }

  @override
  StudioOffer? activeOfferForPackage(String packageId, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final pkg = packages.byId(packageId);
    final basePrice = pkg?.price ?? 0;
    StudioOffer? best;
    var bestTier = 99;
    var bestEffectivePrice = double.infinity;

    for (final offer in _offerStore.all) {
      if (!offer.isLiveAt(current)) continue;
      int tier;
      if (offer.packageId == packageId) {
        tier = 0; // Package-specific offer (highest priority)
      } else if (pkg != null &&
          offer.appliesTo.toLowerCase() == pkg.category.label.toLowerCase()) {
        tier = 1; // Category offer
      } else if (offer.appliesTo == 'All packages') {
        tier = 2; // Studio-wide offer
      } else {
        continue;
      }

      final effectivePrice = offer.applyToPrice(basePrice);
      if (tier < bestTier ||
          (tier == bestTier && effectivePrice < bestEffectivePrice)) {
        best = offer;
        bestTier = tier;
        bestEffectivePrice = effectivePrice;
      }
    }
    return best;
  }

  @override
  List<SocialLink> get socialLinks => _socialLinkStore.links;

  @override
  List<SocialLink> get publicSocialLinks => _socialLinkStore.publicLinks;

  @override
  StudioContactDetails get studioContact => _studioContact;

  @override
  Set<String> get savedPackageIds => Set.unmodifiable(_savedPackageIds);

  @override
  Set<String> get savedOfferIds => Set.unmodifiable(_savedOfferIds);

  @override
  bool isPackageSaved(String id) => _savedPackageIds.contains(id);

  @override
  bool isOfferSaved(String id) => _savedOfferIds.contains(id);

  @override
  void toggleSavedPackage(String id) {
    if (!_savedPackageIds.remove(id)) {
      _savedPackageIds.add(id);
    }
    _onChanged();
  }

  @override
  void toggleSavedOffer(String id) {
    if (!_savedOfferIds.remove(id)) {
      _savedOfferIds.add(id);
    }
    _onChanged();
  }

  @override
  void signOutAll() {
    _activeBookingDraft = null;
    _savedPackageIds.clear();
    _savedOfferIds.clear();
    _reservations.clear();
    customerSession.isAuthenticated = false;
    customerSession.restoreProfile(null);
    _onChanged();
  }

  @override
  List<ScheduleEntry> get scheduleEntries {
    final entries = List.of(_initialSchedule);
    for (final booking in customerBookings.studioBookings) {
      final adminBooking = bookings.byRef(booking.ref);
      if (adminBooking == null) continue;

      final status = customerStatus(adminBooking);
      final index = entries.indexWhere(
        (entry) =>
            entry.bookingRef == null && sameDay(entry.date, booking.when),
      );
      if (adminBooking.releasesSlot) {
        continue;
      }

      final entry = ScheduleEntry(
        date: booking.when,
        time: status == CustomerStatus.confirmed
            ? timeLabel(booking.when)
            : null,
        sessionType: adminBooking.packageName.split(' ').first,
        client: adminBooking.customerName,
        photographer: defaultPhotographer,
        status: switch (status) {
          CustomerStatus.confirmed => ScheduleStatus.confirmed,
          CustomerStatus.pendingVerification =>
            ScheduleStatus.pendingVerification,
          CustomerStatus.paymentDue => ScheduleStatus.unpaid,
          CustomerStatus.rejected => ScheduleStatus.rejected,
          CustomerStatus.cancelled => ScheduleStatus.cancelled,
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

  @override
  bool isBlocked(DateTime date) => _blockedDays.contains(_dayOnly(date));

  @override
  bool isBusy(DateTime date) =>
      _busyDays.contains(_dayOnly(date)) ||
      scheduleEntries.any((entry) => sameDay(entry.date, date));

  @override
  bool isUnavailable(DateTime date) => isBlocked(date) || isBusy(date);

  /// True when at least one start time on [date] can still be booked.
  /// Unlike [isBusy], one booking on a day doesn't make the whole day full.
  bool hasOpenSlot(
    DateTime date, {
    Duration duration = const Duration(hours: 1),
  }) {
    final day = _dayOnly(date);
    if (isBlocked(day) || _busyDays.contains(day)) return false;
    for (var minutes = 0; minutes < 24 * 60; minutes += 30) {
      final start = day.add(Duration(minutes: minutes));
      if (isSlotAvailable(day, timeLabel(start), duration: duration)) {
        return true;
      }
    }
    return false;
  }

  @override
  List<AdminBooking> bookingsOnDate(DateTime date) {
    final target = _dayOnly(date);
    final result = <AdminBooking>[];
    for (final myBooking in customerBookings.studioBookings) {
      if (!sameDay(myBooking.when, target)) continue;
      final admin = bookings.byRef(myBooking.ref);
      if (admin == null) continue;
      if (admin.releasesSlot) {
        continue;
      }
      result.add(admin);
    }
    return result;
  }

  /// Admin booking page: hides cancelled bookings to avoid clutter.
  /// Cancelled records remain in [bookings] so customers still see them.
  List<AdminBooking> get adminVisibleBookings => List.unmodifiable(
    bookings.bookings.where(
      (booking) => customerStatus(booking) != CustomerStatus.cancelled,
    ),
  );

  /// Admin "Customers" page: includes only bookings with status Confirmed.
  List<AdminBooking> get confirmedCustomerBookings => List.unmodifiable(
    bookings.bookings.where(
      (booking) => customerStatus(booking) == CustomerStatus.confirmed,
    ),
  );

  /// Last calendar day to pay the remaining 50% balance (7 days before session).
  static DateTime balanceDueDateFor(DateTime sessionDate) =>
      _dayOnly(sessionDate).subtract(const Duration(days: 7));

  /// Cash deposit deadline: 24 hours after the booking was first created.
  static DateTime depositCashDeadlineFor(DateTime bookedAt) =>
      bookedAt.add(const Duration(hours: 24));

  /// 24-hour window to re-upload/update payment details after the latest rejection.
  DateTime? reuploadDeadlineFor(AdminBooking booking) {
    DateTime? latestRejection;
    for (final entry in booking.history) {
      if (entry.toStatus == PaymentStatus.rejected &&
          (latestRejection == null ||
              entry.timestamp.isAfter(latestRejection))) {
        latestRejection = entry.timestamp;
      }
    }
    return latestRejection?.add(const Duration(hours: 24));
  }

  /// True once the day after the 1-week balance deadline has passed and balance
  /// is still unpaid (does not cancel submissions waiting for verification).
  bool isBalancePaymentOverdue(AdminBooking booking, {DateTime? now}) {
    if (booking.balance.amount <= 0 ||
        booking.balance.status != PaymentStatus.unpaid) {
      return false;
    }
    final session =
        booking.sessionAt ??
        customerBookings.studioBookingByRef(booking.ref)?.when;
    if (session == null) return false;
    final today = _dayOnly(now ?? DateTime.now());
    return today.isAfter(balanceDueDateFor(session));
  }

  /// True once 24 hours have passed since the latest rejection with no re-upload.
  bool isReuploadOverdue(AdminBooking booking, {DateTime? now}) {
    final hasRejected =
        booking.deposit.status == PaymentStatus.rejected ||
        booking.balance.status == PaymentStatus.rejected;
    if (!hasRejected) return false;
    final deadline = reuploadDeadlineFor(booking);
    if (deadline == null) return false;
    return (now ?? DateTime.now()).isAfter(deadline);
  }

  /// Cancels bookings that missed their 24-hour cash deposit deadline or their
  /// 1-week balance payment deadline. Returns the cancelled booking refs.
  List<String> expireOverdueBookings({DateTime? now}) {
    final current = now ?? DateTime.now();
    final expired = <String>[];
    for (final booking in bookings.bookings.toList()) {
      if (booking.isCompleted) continue;
      final status = customerStatus(booking);
      if (status == CustomerStatus.cancelled ||
          status == CustomerStatus.confirmed) {
        continue;
      }
      String? reason;
      if (booking.isDepositCashOverdueAt(current)) {
        reason = 'Cancelled automatically: cash deposit unpaid after 24 hours.';
      } else if (booking.isBalanceOverdueAt(current)) {
        reason = 'Cancelled automatically: full payment unpaid past the 1-week due date.';
      }
      if (reason == null) continue;
      cancelBooking(booking.ref, actor: 'System', note: reason);
      expired.add(booking.ref);
    }
    return expired;
  }

  @override
  bool isSlotAvailable(
    DateTime date,
    String timeSlot, {
    String? excludeBookingRef,
    Duration duration = const Duration(hours: 1),
    bool enforceWorkingHours = true,
  }) {
    if (isBlocked(date) || _busyDays.contains(_dayOnly(date))) return false;
    final start = _slotStart(date, timeSlot);
    if (start == null || duration <= Duration.zero) return false;
    if (enforceWorkingHours &&
        !_workingHours.isWithinWorkingHours(start, duration: duration)) {
      return false;
    }
    final end = start.add(duration);

    for (final booking in customerBookings.studioBookings) {
      if (booking.ref == excludeBookingRef || !sameDay(booking.when, date)) {
        continue;
      }
      final adminBooking = bookings.byRef(booking.ref);
      if (adminBooking == null) continue;
      if (adminBooking.releasesSlot) {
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

    for (final lock in _remoteLocks) {
      if (lock.bookingRef == excludeBookingRef) continue;
      // Bookings this phone already knows about were checked above.
      if (customerBookings.studioBookingByRef(lock.bookingRef) != null) {
        continue;
      }
      if (_overlaps(start, end, lock.start, lock.end)) return false;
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

  @override
  List<DateTime> findNearestAvailableDates(
    DateTime fromDate, {
    int count = 3,
    String timeSlot = '09:00 AM',
    Duration duration = const Duration(hours: 1),
  }) {
    final results = <DateTime>[];
    var cursor = _dayOnly(fromDate).add(const Duration(days: 1));
    for (var i = 0; i < 60 && results.length < count; i++) {
      if (isSlotAvailable(
        cursor,
        timeSlot,
        duration: duration,
        enforceWorkingHours: true,
      )) {
        results.add(cursor);
      }
      cursor = cursor.add(const Duration(days: 1));
    }
    return results;
  }

  @override
  Future<BookingCreationResult> createBookingAtomic({
    required BookingDraft draft,
    required PaymentMethod method,
    Uint8List? receiptBytes,
    String? receiptFileName,
  }) async {
    if (_pendingBookingRefs.contains(draft.ref) ||
        bookings.byRef(draft.ref) != null ||
        customerBookings.studioBookingByRef(draft.ref) != null) {
      return const BookingCreationResult.conflict(
        message: 'This booking reference has already been submitted.',
        alternatives: [],
      );
    }

    final slotTime = timeLabel(draft.when);
    final duration = draft.package.bookingDuration;
    // Ignore the hold the payment screen placed on this slot for this same
    // booking, otherwise the booking blocks itself.
    final available = isSlotAvailable(
      draft.when,
      slotTime,
      duration: duration,
      excludeBookingRef: draft.ref,
    );
    if (!available) {
      return BookingCreationResult.conflict(
        message: 'That time was just taken.',
        alternatives: findNearestAvailableDates(
          draft.when,
          timeSlot: slotTime,
          duration: duration,
        ),
      );
    }

    // Sync can replace the local stores while a submission is still pending.
    _pendingBookingRefs.add(draft.ref);
    try {
      tryReserveSlot(draft.ref, draft.when, slotTime, duration: duration);
      final profile = customerSession.currentUser;
      _bookingDurationMinutes[draft.ref] = duration.inMinutes;
      customerBookings.create(
        draft,
        method,
        receiptBytes: receiptBytes,
        receiptFileName: receiptFileName,
        customerNameOverride: profile?.name,
        customerPhone: profile?.phone,
        customerEmailOverride: customerSession.loginEmail ?? profile?.email,
        customerUid: customerSession.uid,
      );
      final remote = remoteCreateBooking;
      if (remote != null) {
        final problem = await remote(draft.ref, duration);
        if (problem != null) {
          customerBookings.remove(draft.ref);
          final isSlotConflict = problem == 'That time was just taken.';
          return BookingCreationResult.conflict(
            message: problem,
            alternatives: isSlotConflict
                ? findNearestAvailableDates(
                    draft.when,
                    timeSlot: slotTime,
                    duration: duration,
                  )
                : const [],
          );
        }
      }
      await flush();
      return BookingCreationResult.ok(draft.ref);
    } finally {
      _pendingBookingRefs.remove(draft.ref);
      if (bookings.byRef(draft.ref) == null) {
        _bookingDurationMinutes.remove(draft.ref);
      }
      releaseSlotReservation(draft.ref);
    }
  }

  @override
  Future<void> transitionPaymentStatus({
    required String bookingRef,
    required PaymentStage stage,
    required PaymentStatus nextStatus,
    required String actor,
    String? note,
    double? receivedAmount,
    DateTime? receivedAt,
    bool allowReuploadRequest = false,
  }) async {
    final booking = bookings.byRef(bookingRef);
    if (booking == null) {
      throw const DomainRuleException('Booking not found.');
    }
    booking.validatePayment(stage, nextStatus, receivedAmount);
    final currentPayment = booking.paymentFor(stage);
    StudioRules.assertTransition(
      currentPayment.status,
      nextStatus,
      method: currentPayment.method,
      allowReuploadRequest: allowReuploadRequest,
    );

    final updatedPayment = currentPayment.copyWith(
      status: nextStatus,
      receivedAmount: receivedAmount,
      receivedAt: receivedAt,
      rejectionNote: note,
    );
    final entry = BookingHistoryEntry(
      timestamp: DateTime.now(),
      actor: actor,
      action: _historyActionLabel(stage, nextStatus, allowReuploadRequest),
      fromStatus: currentPayment.status,
      toStatus: nextStatus,
      note: note,
    );

    bookings.replaceBooking(
      booking.withPayment(updatedPayment, historyEntry: entry),
    );
    await flush();
  }

  static String _historyActionLabel(
    PaymentStage stage,
    PaymentStatus next,
    bool isReuploadRequest,
  ) {
    final stageName = stage == PaymentStage.deposit ? 'Deposit' : 'Balance';
    if (isReuploadRequest && next == PaymentStatus.unpaid) {
      return '$stageName new receipt requested';
    }
    return switch (next) {
      PaymentStatus.paid => '$stageName approved',
      PaymentStatus.rejected => '$stageName rejected',
      PaymentStatus.cancelled => 'Booking cancelled',
      PaymentStatus.pendingVerification => '$stageName receipt uploaded',
      PaymentStatus.unpaid => '$stageName reset to unpaid',
    };
  }

  @override
  Future<void> recordManualPayment({
    required String bookingRef,
    required PaymentStage stage,
    required double amount,
    required DateTime receivedAt,
    required String actor,
  }) async {
    final booking = bookings.byRef(bookingRef);
    if (booking == null) throw const DomainRuleException('Booking not found.');
    booking.validateCash(stage, amount);
    await transitionPaymentStatus(
      bookingRef: bookingRef,
      stage: stage,
      nextStatus: PaymentStatus.paid,
      actor: actor,
      receivedAmount: amount,
      receivedAt: receivedAt,
      note: 'Manual payment recorded (${formatRm(amount)})',
    );
  }

  @override
  Future<void> sendPaymentReminder(
    String bookingRef, {
    String actor = 'Admin',
  }) async {
    final booking = bookings.byRef(bookingRef);
    if (booking == null) {
      throw const DomainRuleException('Booking not found.');
    }
    final now = DateTime.now();
    bookings.replaceBooking(
      booking.withHistory(
        BookingHistoryEntry(
          timestamp: now,
          actor: actor,
          action: 'Payment reminder sent',
          note:
              'Reminded ${booking.customerName} for ${booking.current.stageWord}',
        ),
        lastReminderSentAt: now,
      ),
    );
    await flush();
  }

  bool tryReserveSlot(
    String reservationId,
    DateTime date,
    String timeSlot, {
    Duration duration = const Duration(hours: 1),
    String? excludeBookingRef,
    bool enforceWorkingHours = true,
  }) {
    if (!isSlotAvailable(
      date,
      timeSlot,
      duration: duration,
      // A hold never blocks itself (e.g. when the customer presses Pay again).
      excludeBookingRef: excludeBookingRef ?? reservationId,
      enforceWorkingHours: enforceWorkingHours,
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

  void _applyStatusTransitionSync(
    String ref,
    PaymentStatus status, {
    String actor = 'Admin',
    String? note,
  }) {
    final booking = bookings.byRef(ref);
    if (booking == null) return;
    final target = booking.current;
    booking.validatePayment(target.stage, status, null);
    StudioRules.assertTransition(target.status, status, method: target.method);
    final updated = booking.withPayment(
      target.copyWith(status: status, rejectionNote: note),
      historyEntry: BookingHistoryEntry(
        timestamp: DateTime.now().toUtc(),
        actor: actor,
        action: _historyActionLabel(target.stage, status, false),
        fromStatus: target.status,
        toStatus: status,
        note: note,
      ),
    );
    bookings.replaceBooking(updated);
  }

  void setBookingStatus(
    String ref,
    PaymentStatus status, {
    String actor = 'Admin',
    String? note,
  }) {
    _applyStatusTransitionSync(ref, status, actor: actor, note: note);
  }

  void cancelBooking(String ref, {String actor = 'Admin', String? note}) {
    _applyStatusTransitionSync(
      ref,
      PaymentStatus.cancelled,
      actor: actor,
      note: note ?? 'Booking cancelled',
    );
  }

  @override
  void addPackage(StudioPackage package) => packages.add(package);

  @override
  void updatePackage(StudioPackage package) => packages.update(package);

  @override
  void setPackageVisible(String id, bool visible) =>
      packages.setVisible(id, visible);

  @override
  void deletePackage(String id) => packages.delete(id);

  @override
  void addOffer(StudioOffer offer) => _offerStore.add(offer);

  @override
  void removeOffer(String id) => _offerStore.remove(id);

  @override
  void setBlockedDay(DateTime date, bool blocked) {
    final day = _dayOnly(date);
    final changed = blocked ? _blockedDays.add(day) : _blockedDays.remove(day);
    if (changed) {
      _isLoading = true;
      try {
        _workingHours.replaceAll(_workingHours.days.toList(), _blockedDays);
      } finally {
        _isLoading = false;
      }
      _onChanged();
    }
  }

  @override
  void updateWorkingHours(List<DaySchedule> days, Set<DateTime> blockedDates) {
    final error = WorkingHoursStore.validationError(days);
    if (error != null) throw DomainRuleException(error);
    _blockedDays
      ..clear()
      ..addAll(blockedDates.map(_dayOnly));
    _isLoading = true;
    try {
      _workingHours.replaceAll(days, _blockedDays);
    } finally {
      _isLoading = false;
    }
    _onChanged();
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

  @override
  void addSocialLink(SocialLink link) => _socialLinkStore.add(link);

  @override
  void updateSocialLink(
    String id, {
    String? app,
    String? handle,
    bool? isPublic,
  }) =>
      _socialLinkStore.update(id, app: app, handle: handle, isPublic: isPublic);

  @override
  void removeSocialLink(String id) => _socialLinkStore.remove(id);

  @override
  void updateStudioContact(StudioContactDetails details) {
    _studioContact = details;
    _onChanged();
  }

  void _onWorkingHoursChanged() {
    if (_isLoading) return;
    _blockedDays
      ..clear()
      ..addAll(_workingHours.blockedDates.map(_dayOnly));
    _onChanged();
  }

  void _onBookingDataChanged() {
    if (!_isLoading) _rememberBookingDurations();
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
    'version': 2,
    'bookings': bookings.bookings.map(_adminBookingToJson).toList(),
    'bookingDurationMinutes': _bookingDurationMinutes,
    'customerBookings': customerBookings.studioBookings
        .map(_customerBookingToJson)
        .toList(),
    'packages': packages.packages.map(_packageToJson).toList(),
    'blockedDays': _blockedDays.map((date) => date.toIso8601String()).toList(),
    'busyDays': _busyDays.map((date) => date.toIso8601String()).toList(),
    'promotions': _promotions.map(_promotionToJson).toList(),
    'profile': _profileToJson(customerSession.currentUser),
    'workingHours': _workingHours.days.map((d) => d.toJson()).toList(),
    'offers': _offerStore.all.map((o) => o.toJson()).toList(),
    'socialLinks': _socialLinkStore.links.map((l) => l.toJson()).toList(),
    'studioContact': {
      'studioName': _studioContact.studioName,
      'phone': _studioContact.phone,
      'email': _studioContact.email,
      'whatsapp': _studioContact.whatsapp,
    },
    'savedPackageIds': _savedPackageIds.toList(),
    'savedOfferIds': _savedOfferIds.toList(),
  };

  /// The same format the app uses to save bookings on the phone, reused for
  /// Firestore.
  static Map<String, Object?> bookingToJson(AdminBooking booking) =>
      _adminBookingToJson(booking);

  /// Reads a booking saved with [bookingToJson].
  static AdminBooking bookingFromJson(Object? value) =>
      _readAdminBooking(value);

  static Map<String, Object?> _adminBookingToJson(AdminBooking booking) => {
    'ref': booking.ref,
    'customerPhone': booking.customerPhone,
    'customerUid': booking.customerUid,
    'sessionAt': booking.sessionAt?.toIso8601String(),
    'customerName': booking.customerName,
    'packageName': booking.packageName,
    'total': booking.total,
    'dateLabel': booking.dateLabel,
    'sortKey': booking.sortKey,
    'dueKey': booking.dueKey,
    'balanceDue': booking.balanceDue,
    'requiresFullPayment': booking.requiresFullPayment,
    'history': booking.history.map((h) => h.toJson()).toList(),
    'lastReminderSentAt': booking.lastReminderSentAt?.toIso8601String(),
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
    'receiptStoragePath': payment.receiptStoragePath,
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
    'locationLatitude': booking.locationLatitude,
    'locationLongitude': booking.locationLongitude,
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
    'photos': package.photos.map(base64Encode).toList(),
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
    final rawHistory = map['history'];
    final history = rawHistory is List
        ? rawHistory
              .whereType<Map>()
              .map(
                (m) => BookingHistoryEntry.fromJson(m.cast<String, Object?>()),
              )
              .toList()
        : const <BookingHistoryEntry>[];
    return AdminBooking(
      ref: _readString(map['ref'], 'booking.ref'),
      customerUid: _readNullableString(
        map['customerUid'],
        'booking.customerUid',
      ),
      customerPhone: _readNullableString(
        map['customerPhone'],
        'booking.customerPhone',
      ),
      sessionAt: _readNullableDate(map['sessionAt'], 'booking.sessionAt'),
      customerName: _readString(map['customerName'], 'booking.customerName'),
      packageName: _readString(map['packageName'], 'booking.packageName'),
      total: _readDouble(map['total'], 'booking.total'),
      dateLabel: _readString(map['dateLabel'], 'booking.dateLabel'),
      sortKey: _readInt(map['sortKey'], 'booking.sortKey'),
      dueKey: _readInt(map['dueKey'], 'booking.dueKey'),
      balanceDue: _readString(map['balanceDue'], 'booking.balanceDue'),
      requiresFullPayment: map['requiresFullPayment'] as bool? ?? false,
      history: history,
      lastReminderSentAt: _readNullableDate(
        map['lastReminderSentAt'],
        'booking.lastReminderSentAt',
      ),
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
      receiptStoragePath: _readNullableString(
        map['receiptStoragePath'],
        'receiptStoragePath',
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
      locationLatitude: _readNullableDouble(
        map['locationLatitude'],
        'customerBooking.locationLatitude',
      ),
      locationLongitude: _readNullableDouble(
        map['locationLongitude'],
        'customerBooking.locationLongitude',
      ),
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
      photos: (map['photos'] as List? ?? const [])
          .whereType<String>()
          .map(base64Decode)
          .toList(),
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

  bool _rememberBookingDurations() {
    final currentBookings = bookings.bookings;
    final refs = currentBookings.map((booking) => booking.ref).toSet();
    final previousCount = _bookingDurationMinutes.length;
    _bookingDurationMinutes.removeWhere((ref, _) => !refs.contains(ref));
    var changed = _bookingDurationMinutes.length != previousCount;

    // Firestore's slot locks record the duration used when the booking was made.
    for (final lock in _remoteLocks) {
      final ref = lock.bookingRef;
      final minutes = lock.end.difference(lock.start).inMinutes;
      if (refs.contains(ref) &&
          minutes > 0 &&
          _bookingDurationMinutes[ref] != minutes) {
        _bookingDurationMinutes[ref] = minutes;
        changed = true;
      }
    }

    // Older local bookings only stored the package name. Snapshot a matching
    // duration while the original package details are still available.
    for (final booking in currentBookings) {
      if (_bookingDurationMinutes.containsKey(booking.ref)) continue;
      final minutes = _legacyBookingDurationMinutes(booking);
      if (minutes == null) continue;
      _bookingDurationMinutes[booking.ref] = minutes;
      changed = true;
    }
    return changed;
  }

  Duration _bookingDuration(AdminBooking booking) =>
      Duration(minutes: _bookingDurationMinutes[booking.ref] ?? 60);

  int? _legacyBookingDurationMinutes(AdminBooking booking) {
    for (final package in packages.packages) {
      if (package.name == booking.packageName) {
        final minutes = (package.durationHours * 60).round();
        return minutes > 0 ? minutes : 1;
      }
    }
    return null;
  }

  static bool _overlaps(
    DateTime firstStart,
    DateTime firstEnd,
    DateTime secondStart,
    DateTime secondEnd,
  ) => firstStart.isBefore(secondEnd) && secondStart.isBefore(firstEnd);

  @override
  void dispose() {
    bookings.removeListener(_onBookingDataChanged);
    customerBookings.removeListener(_onChanged);
    packages.removeListener(_onBookingDataChanged);
    customerSession.removeListener(_onSessionChanged);
    _workingHours.removeListener(_onWorkingHoursChanged);
    _offerStore.removeListener(_onChanged);
    _socialLinkStore.removeListener(_onChanged);
    super.dispose();
  }
}

final studioRepository = StudioRepository();
