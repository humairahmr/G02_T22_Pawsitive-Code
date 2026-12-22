import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

void main() {
  // A Tuesday: the studio is open 9 AM to 6 PM.
  final tuesday = DateTime(2027, 1, 5);
  late BookingStore payments;
  late MyBookingStore mine;
  late StudioRepository repository;

  setUp(() {
    payments = BookingStore([]);
    mine = MyBookingStore(payments: payments, initial: []);
    repository = StudioRepository(
      bookings: payments,
      packages: PackageStore([]),
      customerBookings: mine,
      initialSchedule: [],
      blockedDays: [],
      busyDays: [],
      promotions: [],
    );
  });
  tearDown(() {
    repository.dispose();
    mine.dispose();
  });

  void book(String ref, int hour) => mine.create(
    BookingDraft(
      ref: ref,
      package: samplePackages.first,
      when: tuesday.add(Duration(hours: hour)),
    ),
    PaymentMethod.cash,
  );

  test('one booking does not make the whole day fully booked', () {
    book('A', 10);
    expect(repository.isBusy(tuesday), isTrue);
    expect(repository.hasOpenSlot(tuesday), isTrue);
  });

  test('a day with every time taken is fully booked', () {
    for (var hour = 9; hour < 18; hour++) {
      book('B$hour', hour);
    }
    expect(repository.hasOpenSlot(tuesday), isFalse);
  });

  test('closed, blocked and busy days have no open slots', () {
    expect(repository.hasOpenSlot(DateTime(2027, 1, 10)), isFalse); // Sunday
    repository.setBlockedDay(tuesday, true);
    expect(repository.hasOpenSlot(tuesday), isFalse);
    repository.setBlockedDay(tuesday, false);
    repository.setBusyDay(tuesday, true);
    expect(repository.hasOpenSlot(tuesday), isFalse);
  });
}
