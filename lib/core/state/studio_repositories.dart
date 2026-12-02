import 'package:flutter/foundation.dart';

import '../../../core/auth/customer_session.dart';
import '../../../features/admin/admin_offers_screen.dart';
import '../../../features/admin/admin_schedule_screen.dart';
import '../../../features/admin/admin_social_media_screen.dart';
import '../../../features/admin/admin_working_hours_screen.dart';
import '../../../features/admin/models/admin_booking.dart';
import '../../../features/admin/models/payment_review.dart';
import '../../../features/admin/models/studio_package.dart';
import '../../../features/customer/models/my_booking.dart';

/// Admin-managed studio contact details used by Customer "Contact studio".
@immutable
class StudioContactDetails {
  const StudioContactDetails({
    required this.studioName,
    required this.phone,
    required this.email,
    required this.whatsapp,
  });

  final String studioName;
  final String phone;
  final String email;
  final String whatsapp;

  StudioContactDetails copyWith({
    String? studioName,
    String? phone,
    String? email,
    String? whatsapp,
  }) {
    return StudioContactDetails(
      studioName: studioName ?? this.studioName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      whatsapp: whatsapp ?? this.whatsapp,
    );
  }
}

/// Result of an atomic booking creation attempt.
@immutable
class BookingCreationResult {
  const BookingCreationResult._({
    required this.success,
    this.bookingRef,
    this.errorMessage,
    this.suggestedAlternatives = const [],
  });

  const BookingCreationResult.ok(String ref)
    : this._(success: true, bookingRef: ref);

  const BookingCreationResult.conflict({
    required String message,
    required List<DateTime> alternatives,
  }) : this._(
         success: false,
         errorMessage: message,
         suggestedAlternatives: alternatives,
       );

  final bool success;
  final String? bookingRef;
  final String? errorMessage;
  final List<DateTime> suggestedAlternatives;
}

abstract interface class BookingRepository implements Listenable {
  BookingStore get bookings;
  MyBookingStore get customerBookings;
  List<ScheduleEntry> get scheduleEntries;

  bool isSlotAvailable(
    DateTime date,
    String timeSlot, {
    String? excludeBookingRef,
    Duration duration = const Duration(hours: 1),
  });

  List<DateTime> findNearestAvailableDates(
    DateTime fromDate, {
    int count = 3,
    String timeSlot = '09:00 AM',
    Duration duration = const Duration(hours: 1),
  });

  Future<BookingCreationResult> createBookingAtomic({
    required BookingDraft draft,
    required PaymentMethod method,
    Uint8List? receiptBytes,
    String? receiptFileName,
  });

  Future<void> transitionPaymentStatus({
    required String bookingRef,
    required PaymentStage stage,
    required PaymentStatus nextStatus,
    required String actor,
    String? note,
    double? receivedAmount,
    DateTime? receivedAt,
    bool allowReuploadRequest = false,
  });

  Future<void> recordManualPayment({
    required String bookingRef,
    required PaymentStage stage,
    required double amount,
    required DateTime receivedAt,
    required String actor,
  });

  Future<void> sendPaymentReminder(String bookingRef, {String actor = 'Admin'});
}

abstract interface class PackageRepository implements Listenable {
  PackageStore get packages;
  List<StudioPackage> get visiblePackages;
  void addPackage(StudioPackage package);
  void updatePackage(StudioPackage package);
  void setPackageVisible(String id, bool visible);
  void deletePackage(String id);
}

abstract interface class OfferRepository implements Listenable {
  List<StudioOffer> get offers;
  List<StudioOffer> get liveOffers;
  StudioOffer? activeOfferForPackage(String packageId, {DateTime? now});
  void addOffer(StudioOffer offer);
  void removeOffer(String id);
}

abstract interface class ScheduleRepository implements Listenable {
  List<DaySchedule> get workingDays;
  List<DateTime> get blockedDays;
  List<DateTime> get busyDays;
  bool isBlocked(DateTime date);
  bool isBusy(DateTime date);
  bool isUnavailable(DateTime date);
  List<AdminBooking> bookingsOnDate(DateTime date);
  void setBlockedDay(DateTime date, bool blocked);
  void updateWorkingHours(List<DaySchedule> days, Set<DateTime> blockedDates);
}

abstract interface class ProfileRepository implements Listenable {
  CustomerSession get customerSession;
  Set<String> get savedPackageIds;
  Set<String> get savedOfferIds;
  bool isPackageSaved(String id);
  bool isOfferSaved(String id);
  void toggleSavedPackage(String id);
  void toggleSavedOffer(String id);
  void signOutAll();
}

abstract interface class SocialRepository implements Listenable {
  List<SocialLink> get socialLinks;
  List<SocialLink> get publicSocialLinks;
  StudioContactDetails get studioContact;
  void addSocialLink(SocialLink link);
  void updateSocialLink(
    String id, {
    String? app,
    String? handle,
    bool? isPublic,
  });
  void removeSocialLink(String id);
  void updateStudioContact(StudioContactDetails details);
}
