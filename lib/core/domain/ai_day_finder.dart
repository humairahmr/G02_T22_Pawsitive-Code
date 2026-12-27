import 'package:flutter/foundation.dart';

import '../state/studio_repositories.dart';
import 'validators.dart';

@immutable
class SuggestedDay {
  const SuggestedDay({
    required this.date,
    required this.reason,
    required this.recommendedTime,
  });

  final DateTime date;
  final String reason;
  final String recommendedTime;
}

/// Interface so a real AI service can replace deterministic rules later.
abstract interface class AiDayFinderService {
  List<SuggestedDay> suggestDays({
    required String sessionType,
    required String timeOfDay,
    required DateTime fromDate,
    DateTime? maternityDueDate,
    String? location,
    Duration duration = const Duration(hours: 1),
    int limit = 3,
  });
}

/// Deterministic day finder backed by real studio availability.
class DeterministicAiDayFinder implements AiDayFinderService {
  const DeterministicAiDayFinder({
    required this.scheduleRepository,
    required this.bookingRepository,
  });

  final ScheduleRepository scheduleRepository;
  final BookingRepository bookingRepository;

  @override
  List<SuggestedDay> suggestDays({
    required String sessionType,
    required String timeOfDay,
    required DateTime fromDate,
    DateTime? maternityDueDate,
    String? location,
    Duration duration = const Duration(hours: 1),
    int limit = 3,
  }) {
    final recommendedTime = switch (timeOfDay) {
      'Afternoon' => '2:00 PM',
      'Golden Hour' => '5:00 PM',
      'Evening' => '7:00 PM',
      _ => '9:00 AM',
    };
    final slotQuery = switch (timeOfDay) {
      'Afternoon' => '02:00 PM',
      'Golden Hour' => '05:00 PM',
      'Evening' => '07:00 PM',
      _ => '09:00 AM',
    };

    // Start at the first date the booking screen accepts (7 days ahead).
    var searchStart = StudioValidators.earliestBookingDate(now: fromDate);
    var searchDays = 45;

    DateTime? windowStart;
    DateTime? windowEnd;
    if (sessionType == 'Maternity' && maternityDueDate != null) {
      // Weeks 28–34 of pregnancy = 12 weeks to 6 weeks before due date.
      windowStart = maternityDueDate.subtract(const Duration(days: 84));
      windowEnd = maternityDueDate.subtract(const Duration(days: 42));
      if (windowStart.isAfter(searchStart)) {
        searchStart = windowStart;
      }
      searchDays = 45;
    }

    final sameTownDays = <SuggestedDay>[];
    final otherDays = <SuggestedDay>[];
    for (var i = 0; i < searchDays; i++) {
      final candidate = searchStart.add(Duration(days: i));
      if (windowEnd != null && candidate.isAfter(windowEnd)) break;
      if (scheduleRepository.isBlocked(candidate)) continue;
      // The whole package must fit, not just its first hour.
      if (!bookingRepository.isSlotAvailable(
        candidate,
        slotQuery,
        duration: duration,
      )) {
        continue;
      }

      final isSameTown = _sharesTownWithExistingShoot(location, candidate);
      final existingCount = scheduleRepository.bookingsOnDate(candidate).length;
      final isWeekday = candidate.weekday <= DateTime.friday;
      final reason = isSameTown
          ? 'Same-town day'
          : switch ((
              windowStart != null && windowEnd != null,
              timeOfDay == 'Golden Hour',
              existingCount >= 1,
              isWeekday,
            )) {
              (true, _, _, _) => 'Ideal weeks 28–34 window',
              (false, true, _, _) => 'Golden-hour light & open slot',
              (false, false, true, _) => 'Only 1 slot left',
              (false, false, false, true) => 'Quiet weekday availability',
              _ => 'Open studio availability',
            };

      final suggestion = SuggestedDay(
        date: candidate,
        reason: reason,
        recommendedTime: recommendedTime,
      );
      if (isSameTown) {
        sameTownDays.add(suggestion);
      } else {
        otherDays.add(suggestion);
      }
    }
    return [...sameTownDays, ...otherDays].take(limit).toList();
  }

  bool _sharesTownWithExistingShoot(
    String? requestedLocation,
    DateTime candidate,
  ) {
    final requestedTokens = _townTokens(requestedLocation);
    if (requestedTokens.isEmpty) return false;
    final bookingsOnDay = bookingRepository.customerBookings.studioBookings.where(
      (b) => b.when.year == candidate.year &&
          b.when.month == candidate.month &&
          b.when.day == candidate.day,
    );
    for (final b in bookingsOnDay) {
      final admin = bookingRepository.bookings.byRef(b.ref);
      if (admin != null && admin.releasesSlot) continue;
      final existingTokens = _townTokens(b.location);
      if (existingTokens.any(requestedTokens.contains)) {
        return true;
      }
    }
    return false;
  }

  static Set<String> _townTokens(String? raw) {
    if (raw == null) return const {};
    const ignored = {'sarawak', 'malaysia'};
    return raw
        .toLowerCase()
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty && !ignored.contains(part))
        .toSet();
  }
}
