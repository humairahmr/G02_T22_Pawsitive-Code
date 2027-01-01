import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_client_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_customers_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/customer_identity.dart';

AdminBooking fixture(
  String? uid,
  String ref, {
  String name = 'Aina',
  bool overdue = false,
}) {
  final b = sampleAdminBookings.firstWhere((b) => b.customerName == 'Siti');
  final data = StudioRepository.bookingToJson(b);
  for (final stage in ['deposit', 'balance']) {
    data[stage] = {
      ...(data[stage] as Map),
      'email': '$ref@example.com',
      'bookingRef': ref,
      'customerName': name,
    };
  }
  return StudioRepository.bookingFromJson({
    ...data,
    'ref': ref,
    'customerUid': uid,
    'customerPhone': 'phone-$ref',
    'customerName': name,
    'dueKey': overdue ? 20200101 : 20990101,
  });
}

void main() {
  test(
    'schedule never guesses between namesakes or replaces a missing ref',
    () {
      final a = fixture('one', 'A');
      final store = BookingStore([a, fixture('two', 'B')]);
      addTearDown(store.dispose);
      AdminBooking? lookup(String? ref) => store.findForSchedule(
        bookingRef: ref,
        client: 'Aina',
        sessionType: a.packageName,
      );
      expect(lookup(null), isNull);
      expect(lookup('missing'), isNull);
      expect(lookup('B')?.customerUid, 'two');
    },
  );

  test(
    'UID survives renames and never matches another account with the same name',
    () {
      const selected = CustomerIdentity(uid: 'one');
      expect(selected.location, '/admin/customers/one');
      expect(selected.matches(fixture('one', 'A', name: 'Changed')), isTrue);
      expect(selected.matches(fixture('two', 'B')), isFalse);
      expect(selected.matches(fixture(null, 'C')), isFalse);
    },
  );
  test('legacy bookings stay separate even for empty IDs', () {
    const legacy = CustomerIdentity(uid: ' ', ref: 'C');
    expect(legacy.location, '/admin/customers/booking/C');
    expect(legacy.matches(fixture(null, 'C')), isTrue);
    expect(legacy.matches(fixture('', 'D')), isFalse);
    expect(legacy.matches(fixture('one', 'C')), isFalse);
  });
  testWidgets('same-name rows isolate overdue badges, contacts and history', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = studioRepository.bookings;
    final before = [...store.bookings];
    addTearDown(() => store.replaceAll(before));
    store.replaceAll([
      fixture('one', 'REF-A'),
      fixture('two', 'REF-B', overdue: true),
    ]);
    CustomerBooking? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminCustomerScreen(onBookingSelected: (row) => selected = row),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aina'), findsNWidgets(2));
    expect(find.text('Overdue'), findsOneWidget);
    await tester.tap(find.text('REF-A@example.com'));
    expect(selected!.identity.location, '/admin/customers/one');
    await tester.pumpWidget(
      MaterialApp(home: AdminClientDetailScreen(identity: selected!.identity)),
    );
    await tester.pumpAndSettle();
    for (final text in ['REF-A@example.com', 'phone-REF-A', 'REF-A']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.textContaining('REF-B'), findsNothing);
  });
}
