import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'admin_booking.dart';
import 'studio_package.dart';

/// A customer review as the admin sees it.
///
/// Stored in `reviews/{bookingRef}`: rating, review, bookingRef, packageId,
/// createdAt. The admin adds adminReply, repliedAt and isPublic.
@immutable
class AdminReview {
  const AdminReview({
    required this.id,
    required this.customerName,
    required this.category,
    required this.session,
    required this.date,
    required this.rating,
    required this.review,
    required this.isPublic,
    this.adminReply,
  });

  final String id;
  final String customerName;

  /// Null when the review's package can't be found any more.
  final PackageCategory? category;
  final String session;
  final DateTime? date;
  final int rating;
  final String review;
  final bool isPublic;
  final String? adminReply;

  String get dateLabel => date == null ? '' : formatReviewDate(date!);

  /// Builds a review from its Firestore data. The customer's name and the
  /// package come from the booking and package lists when they are loaded.
  /// Returns null for data that isn't a valid review.
  static AdminReview? fromFirestore(
    String id,
    Map<String, dynamic> data, {
    StudioPackage? Function(String id)? packageById,
    AdminBooking? Function(String ref)? bookingByRef,
  }) {
    final rating = data['rating'];
    if (rating is! num ||
        rating < 1 ||
        rating > 5 ||
        rating != rating.round()) {
      return null;
    }
    final ref = data['bookingRef'] as String? ?? id;
    final packageId = data['packageId'] as String?;
    final package = packageId == null ? null : packageById?.call(packageId);
    final booking = bookingByRef?.call(ref);
    final created = data['createdAt'];
    final reply = (data['adminReply'] as String?)?.trim();
    return AdminReview(
      id: id,
      customerName: booking?.customerName ?? 'Booking $ref',
      category: package?.category,
      session: package?.name ?? booking?.packageName ?? 'Photoshoot',
      date: created is Timestamp ? created.toDate() : null,
      rating: rating.toInt(),
      review: (data['review'] as String?)?.trim() ?? '',
      isPublic: data['isPublic'] as bool? ?? true,
      adminReply: reply == null || reply.isEmpty ? null : reply,
    );
  }
}

/// Average rating overall and per package category.
@immutable
class ReviewSummary {
  const ReviewSummary._(this.count, this.average, this.byCategory);

  factory ReviewSummary.from(Iterable<AdminReview> reviews) {
    var total = 0;
    var count = 0;
    final sums = <PackageCategory, (int, int)>{};
    for (final r in reviews) {
      total += r.rating;
      count++;
      final category = r.category;
      if (category == null) continue;
      final (sum, n) = sums[category] ?? (0, 0);
      sums[category] = (sum + r.rating, n + 1);
    }
    return ReviewSummary._(count, count == 0 ? null : total / count, {
      for (final e in sums.entries) e.key: e.value.$1 / e.value.$2,
    });
  }

  final int count;

  /// Null when there are no reviews.
  final double? average;

  /// Only categories that have reviews are present.
  final Map<PackageCategory, double> byCategory;
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String formatReviewDate(DateTime d) =>
    '${d.day} ${_months[d.month - 1]} ${d.year}';
