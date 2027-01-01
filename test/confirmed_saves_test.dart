import 'dart:async';
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/state/firestore_package_sync.dart';
import 'package:pbs_pawsitivecode/core/state/save_tracker.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_package_edit.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';

StudioPackage _pkg(String id, {String? name}) => StudioPackage(
  id: id,
  name: name ?? 'Package $id',
  category: PackageCategory.maternity,
  price: 650,
  durationHours: 1.5,
  description: 'desc',
  included: const ['40 edited photos'],
  photos: const [],
  visible: true,
);

/// A cash booking waiting for the deposit, in a store the test controls.
(BookingStore, MyBookingStore) _cashBooking() {
  final store = BookingStore([]);
  final mine = MyBookingStore(payments: store, initial: []);
  mine.create(
    BookingDraft(
      ref: 'cash',
      package: samplePackages.first,
      when: DateTime.now().add(const Duration(days: 30)),
    ),
    PaymentMethod.cash,
  );
  return (store, mine);
}

Future<void> _rejectDeposit(WidgetTester tester) async {
  await tester.tap(find.text('Reject'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Other'));
  await tester.enterText(find.byType(TextField), 'Cash not received');
  await tester.tap(find.widgetWithText(FilledButton, 'Reject deposit'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Reject payment'));
  await tester.pump();
}

void main() {
  group('SaveTracker', () {
    test('waits for the save and reports a failure', () async {
      final tracker = SaveTracker();
      final done = Completer<void>();
      tracker.track('a', () => done.future);
      var confirmed = false;
      unawaited(tracker.whenSaved('a').then((_) => confirmed = true));
      await Future<void>.delayed(Duration.zero);
      expect(confirmed, isFalse);
      done.complete();
      await Future<void>.delayed(Duration.zero);
      expect(confirmed, isTrue);

      var undone = false;
      tracker.track(
        'b',
        () => throw StateError('refused'),
        onFailed: () => undone = true,
      );
      await expectLater(tracker.whenSaved('b'), throwsStateError);
      expect(undone, isTrue);
    });

    test('nothing to wait for when nothing is being saved', () async {
      await expectLater(SaveTracker().whenSaved('x'), completes);
    });

    test('an older failed save does not undo a newer change', () async {
      final tracker = SaveTracker();
      final first = Completer<void>();
      var undone = false;
      tracker.track('a', () => first.future, onFailed: () => undone = true);
      tracker.track('a', () async {});
      first.completeError(StateError('old'));
      await Future<void>.delayed(Duration.zero);
      expect(undone, isFalse);
      await expectLater(tracker.whenSaved('a'), completes);
    });

    test('a save still waiting for the connection is reported as pending', () {
      final never = Completer<void>().future;
      expect(
        confirmedWithin(never, patience: const Duration(milliseconds: 10)),
        completion(isFalse),
      );
    });
  });

  group('PackageStore', () {
    test('a failed edit goes back to what the server has', () async {
      final store = PackageStore([_pkg('p1')]);
      store.onSaved = (_, _) => throw StateError('offline');
      store.update(_pkg('p1', name: 'Renamed'));
      expect(store.byId('p1')!.name, 'Renamed');
      await expectLater(store.whenSaved('p1'), throwsStateError);
      expect(store.byId('p1')!.name, 'Package p1');
    });

    test('a failed new package is taken off the list', () async {
      final store = PackageStore([]);
      store.onSaved = (_, _) => throw StateError('offline');
      store.add(_pkg('new'));
      await expectLater(store.whenSaved('new'), throwsStateError);
      expect(store.byId('new'), isNull);
    });

    test('an oversized photo is refused by the Firestore save', () async {
      final store = PackageStore([_pkg('p1')]);
      final sync = FirestorePackageSync(
        store: store,
        firestore: FakeFirebaseFirestore(),
        isAdmin: () => true,
      );
      sync.start();
      addTearDown(sync.dispose);
      store.update(
        _pkg(
          'p1',
        ).copyWith(photos: [Uint8List(FirestorePackageSync.maxPhotoBytes + 1)]),
      );
      await expectLater(
        store.whenSaved('p1'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('too large'),
          ),
        ),
      );
      expect(store.byId('p1')!.photos, isEmpty);
    });
  });

  group('package edit screen', () {
    Future<void> pumpEditor(
      WidgetTester tester,
      PackageStore store, {
      VoidCallback? onDone,
    }) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminPackageEditScreen(
            package: store.packages.first,
            store: store,
            onDone: onDone,
          ),
        ),
      );
    }

    testWidgets('says saved only after the server confirms', (tester) async {
      final store = PackageStore([_pkg('p1')]);
      final server = Completer<void>();
      var saves = 0;
      store.onSaved = (_, _) {
        saves++;
        return server.future;
      };
      var done = 0;
      await pumpEditor(tester, store, onDone: () => done++);

      await tester.tap(find.text('Save package'));
      await tester.pump();
      expect(find.text('Package saved'), findsNothing);
      expect(done, 0);
      // The button is busy, so a second tap cannot save twice.
      expect(find.text('Save package'), findsNothing);
      await tester.tap(find.byType(CircularProgressIndicator));
      await tester.pump();
      expect(saves, 1);

      server.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Package saved'), findsOneWidget);
      expect(done, 1);
    });

    testWidgets('says it is waiting when there is no connection', (
      tester,
    ) async {
      final store = PackageStore([_pkg('p1')]);
      final server = Completer<void>();
      store.onSaved = (_, _) => server.future;
      await pumpEditor(tester, store);

      await tester.tap(find.text('Save package'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(find.textContaining('Waiting for connection'), findsOneWidget);
      expect(find.text('Package saved'), findsNothing);

      server.complete();
      await tester.pumpAndSettle();
      expect(find.text('Package saved'), findsOneWidget);
    });

    testWidgets('a failed save keeps the form and can be retried', (
      tester,
    ) async {
      final store = PackageStore([_pkg('p1')]);
      var fail = true;
      final saved = <StudioPackage>[];
      store.onSaved = (_, after) {
        if (fail) throw StateError('Permission denied');
        saved.add(after);
      };
      var done = 0;
      await pumpEditor(tester, store, onDone: () => done++);
      await tester.enterText(find.byType(TextFormField).first, 'New name');

      await tester.tap(find.text('Save package'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Package not saved'), findsOneWidget);
      expect(find.text('Package saved'), findsNothing);
      expect(done, 0);
      // What the admin typed is still there; the list shows the server's copy.
      expect(find.text('New name'), findsOneWidget);
      expect(store.byId('p1')!.name, 'Package p1');

      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(saved.single.name, 'New name');
      expect(store.packages, hasLength(1));
      expect(done, 1);
    });
  });

  group('payment screen', () {
    testWidgets('rejecting a payment is reported only after it is saved', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final (store, mine) = _cashBooking();
      addTearDown(mine.dispose);
      final server = Completer<void>();
      store.onUpdated = (_, _) => server.future;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminBookingDetailScreen(bookingRef: 'cash', store: store),
        ),
      );

      await _rejectDeposit(tester);
      await tester.pump();
      expect(find.text('Deposit payment rejected'), findsNothing);

      server.complete();
      await tester.pumpAndSettle();
      expect(find.text('Deposit payment rejected'), findsOneWidget);
    });

    testWidgets('a failed rejection is undone and can be retried', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final (store, mine) = _cashBooking();
      addTearDown(mine.dispose);
      var fail = true;
      var saves = 0;
      store.onUpdated = (_, _) {
        saves++;
        if (fail) throw StateError('Permission denied');
      };
      await tester.pumpWidget(
        MaterialApp(
          home: AdminBookingDetailScreen(bookingRef: 'cash', store: store),
        ),
      );

      await _rejectDeposit(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('not updated'), findsOneWidget);
      expect(find.text('Deposit payment rejected'), findsNothing);
      expect(store.byRef('cash')!.deposit.status, PaymentStatus.unpaid);

      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(saves, 2);
      expect(store.byRef('cash')!.deposit.status, PaymentStatus.rejected);
      expect(
        store.byRef('cash')!.deposit.rejectionNote,
        contains('Cash not received'),
      );
      expect(find.text('Deposit payment rejected'), findsOneWidget);
    });
  });
}
