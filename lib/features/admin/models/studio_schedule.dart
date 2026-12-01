import 'package:flutter/foundation.dart';

enum ScheduleStatus { confirmed, unpaid, pendingVerification }

@immutable
class ScheduleEntry {
  const ScheduleEntry({
    required this.date,
    required this.sessionType,
    required this.client,
    required this.photographer,
    required this.status,
    this.time,
    this.bookingRef,
  });

  final DateTime date;
  final String? time;
  final String sessionType;
  final String client;
  final String photographer;
  final ScheduleStatus status;
  final String? bookingRef;

  bool get needsAction => status != ScheduleStatus.confirmed;
}

final sampleScheduleEntries = [
  ScheduleEntry(
    date: DateTime(2026, 12, 5),
    time: '10:00 AM',
    sessionType: 'Maternity',
    client: 'Siti',
    photographer: 'Miri',
    status: ScheduleStatus.confirmed,
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 12),
    time: '08:00 AM',
    sessionType: 'Graduation',
    client: 'Ros',
    photographer: 'Miri',
    status: ScheduleStatus.confirmed,
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 12),
    time: '11:00 AM',
    sessionType: 'Wedding',
    client: 'Umang',
    photographer: 'Miri',
    status: ScheduleStatus.confirmed,
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 13),
    sessionType: 'Graduation',
    client: 'Ros',
    photographer: 'Miri',
    status: ScheduleStatus.unpaid,
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 13),
    sessionType: 'Wedding',
    client: 'Umang',
    photographer: 'Miri',
    status: ScheduleStatus.pendingVerification,
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 19),
    time: '09:00 AM',
    sessionType: 'Pre-Wed',
    client: 'Fong',
    photographer: 'Miri',
    status: ScheduleStatus.confirmed,
  ),
];

final sampleBlockedDays = {DateTime(2026, 12, 25), DateTime(2026, 12, 26)};
