import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pbs_pawsitivecode/core/auth/auth_state.dart';
import 'package:pbs_pawsitivecode/core/state/firestore_booking_sync.dart';
import 'package:pbs_pawsitivecode/core/state/firestore_receipts.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repositories.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

Future<void> _waitUntil(
  Future<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

Uint8List _sampleJpeg([int shade = 128]) {
  final image = img.Image(width: 2, height: 2);
  for (final pixel in image) {
    pixel
      ..r = shade
      ..g = shade
      ..b = shade;
  }
  return Uint8List.fromList(img.encodeJpg(image));
}

/// Who is signed in on a pretend phone.
class _Auth extends ChangeNotifier {
  _Auth(this.uid, {this.admin = false});
  String? uid;
  bool admin;
  void signOut() {
    uid = null;
    admin = false;
    notifyListeners();
  }
}

/// One phone running the app: its own stores, repository and sync.
class _Phone {
  _Phone(FakeFirebaseFirestore db, this.auth, {DateTime Function()? clock}) {
    bookings = BookingStore([]);
    mine = MyBookingStore(payments: bookings, initial: []);
    repo = StudioRepository(
      bookings: bookings,
      packages: PackageStore(samplePackages),
      customerBookings: mine,
      initialSchedule: [],
      blockedDays: [],
      busyDays: [],
    );
    sync = FirestoreBookingSync(
      repository: repo,
      firestore: db,
      currentUid: () => auth.uid,
      isAdmin: () => auth.admin,
      authChanges: auth,
      clock: clock,
    );
  }

  final _Auth auth;
  late final BookingStore bookings;
  late final MyBookingStore mine;
  late final StudioRepository repo;
  late final FirestoreBookingSync sync;

  Future<void> start() async {
    await repo.load();
    sync.start();
    await _settle();
  }

  Future<void> stop() async {
    await sync.dispose();
    repo.dispose();
    mine.dispose();
  }

  Future<BookingCreationResult> book(String ref, DateTime when) =>
      repo.createBookingAtomic(
        draft: BookingDraft(
          ref: ref,
          package: samplePackages.first,
          when: when,
        ),
        method: PaymentMethod.cash,
      );
}

Uint8List _oversizedValidPdf() {
  final len = FirestoreReceipts.maxStoredBytes + 10;
  return Uint8List(len)
    ..setRange(0, 8, '%PDF-1.4'.codeUnits)
    ..setRange(len - 5, len, '%%EOF'.codeUnits);
}

void main() {
  // A Monday at 10:00, inside the default working hours.
  final slot = DateTime(2027, 1, 4, 10);

  late FakeFirebaseFirestore db;
  late _Phone alice;
  late _Phone bob;
  late _Phone admin;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    alice = _Phone(db, _Auth('alice'));
    bob = _Phone(db, _Auth('bob'));
    admin = _Phone(db, _Auth('admin1', admin: true));
    await alice.start();
    await bob.start();
    await admin.start();
  });

  tearDown(() async {
    await alice.stop();
    await bob.stop();
    await admin.stop();
  });

  test('a booking is saved with its owner, session and slot lock', () async {
    final result = await alice.book('BBS-270104-101', slot);
    expect(result.success, isTrue);

    final doc = await db.collection('bookings').doc('BBS-270104-101').get();
    expect(doc.data()!['customerUid'], 'alice');
    expect(doc.data()!['session']['when'], slot.toIso8601String());
    expect(doc.data()!['total'], samplePackages.first.price);
    final keys = (doc.data()!['slotKeys'] as List).cast<String>();
    // Wedding Classic lasts 2 hours, so four half-hour locks.
    expect(keys.length, 4);
    for (final k in keys) {
      final lock = await db.collection('slotLocks').doc(k).get();
      expect(lock.data()!['active'], isTrue);
    }
  });

  for (final legacy in [false, true]) {
    test('11:30 checkout works after a ${legacy ? 'legacy' : 'new'} booking', () async {
      const firstRef = 'BBS-270104-101';
      final boundary = slot.add(const Duration(minutes: 90));
      if (legacy) {
        final hourlyKey = boundary.toUtc().toIso8601String().substring(0, 13);
        await db.collection('slotLocks').doc(hourlyKey).set({
          'active': true,
          'bookingRef': firstRef,
          'startUtc': Timestamp.fromDate(slot),
          'endUtc': Timestamp.fromDate(boundary),
        });
      } else {
        final first = await alice.repo.createBookingAtomic(
          draft: BookingDraft(
            ref: firstRef,
            package: samplePackages.first.copyWith(durationHours: 1.5),
            when: slot,
          ),
          method: PaymentMethod.cash,
        );
        expect(first.success, isTrue);
      }
      await _settle();

      expect(bob.repo.isSlotAvailable(boundary, '11:30 AM'), isTrue);
      expect(bob.repo.isSlotAvailable(boundary, '11:00 AM'), isFalse);

      // Simulate a stale client so the transaction itself must detect overlap.
      bob.repo.setRemoteSlotLocks([]);
      final overlap = await bob.book(
        'BBS-270104-102',
        boundary.subtract(const Duration(minutes: 30)),
      );
      expect(overlap.errorMessage, 'That time was just taken.');
      expect(bob.bookings.byRef('BBS-270104-102'), isNull);

      final next = await bob.book('BBS-270104-103', boundary);
      expect(next.success, isTrue);
      final doc = await db.collection('bookings').doc('BBS-270104-103').get();
      expect(
        doc.data()!['slotKeys'],
        slotKeysFor(boundary, boundary.add(const Duration(hours: 2))),
      );
    });
  }

  test('a second customer cannot take the same time', () async {
    expect((await alice.book('BBS-270104-101', slot)).success, isTrue);
    await _settle();

    // Bob's phone already knows the slot is taken, from the locks.
    expect(bob.repo.isSlotAvailable(slot, '10:00 AM'), isFalse);

    // Even if he tries at the same moment, Firestore refuses.
    final result = await bob.book('BBS-270104-102', slot);
    expect(result.success, isFalse);
    expect(result.errorMessage, 'That time was just taken.');
    expect(bob.bookings.byRef('BBS-270104-102'), isNull);
    expect(
      (await db.collection('bookings').doc('BBS-270104-102').get()).exists,
      isFalse,
    );
  });

  test(
    'each customer only sees their own bookings; the admin sees all',
    () async {
      await alice.book('BBS-270104-101', slot);
      await bob.book('BBS-270105-102', slot.add(const Duration(days: 1)));
      await _settle();

      expect(alice.bookings.bookings.map((b) => b.ref), ['BBS-270104-101']);
      expect(bob.bookings.bookings.map((b) => b.ref), ['BBS-270105-102']);
      expect(admin.bookings.bookings.length, 2);
      expect(admin.mine.byRef('BBS-270104-101')!.when, slot);
    },
  );

  test(
    'the admin approving a payment shows up on the customer phone',
    () async {
      final ref = 'BBS-270104-101';
      await alice.book(ref, slot);
      await _settle();

      authState.signInAs(AuthRole.admin, uid: 'staff-143');
      addTearDown(authState.signOut);
      await admin.repo.recordManualPayment(
        bookingRef: ref,
        stage: PaymentStage.deposit,
        amount: admin.bookings.byRef(ref)!.deposit.amount,
        receivedAt: DateTime.now(),
      );
      await _settle();

      expect(alice.bookings.byRef(ref)!.deposit.status, PaymentStatus.paid);
      final doc = await db.collection('bookings').doc(ref).get();
      expect(doc.data()!['history'].last['actorUid'], 'staff-143');
      expect(alice.bookings.byRef(ref)!.history.last.actorUid, 'staff-143');
      expect(doc.data()!['deposit']['status'], 'paid');
    },
  );

  test('a customer uploading a receipt is saved without the image', () async {
    final ref = 'BBS-270104-101';
    await alice.book(ref, slot);
    await _settle();

    alice.mine.submitPayment(
      ref,
      PaymentStage.deposit,
      PaymentMethod.qrCode,
      receiptBytes: _sampleJpeg(),
      receiptFileName: 'receipt.jpg',
    );
    await _waitUntil(() async {
      final snap = await db.collection('bookings').doc(ref).get();
      return snap.data()?['deposit']?['status'] == 'pendingVerification';
    });
    await _settle();

    final doc = await db.collection('bookings').doc(ref).get();
    expect(doc.data()!['deposit']['status'], 'pendingVerification');
    expect(doc.data()!['deposit']['receiptFileName'], 'receipt.jpg');
    expect(doc.data()!['deposit'].containsKey('receiptBytes'), isFalse);
    // The customer's own phone keeps showing the receipt.
    expect(alice.bookings.byRef(ref)!.deposit.receiptBytes, isNotNull);
    expect(
      admin.bookings.byRef(ref)!.deposit.status,
      PaymentStatus.pendingVerification,
    );
  });

  test('receipt Storage URLs persist locally but are omitted from Firestore', () async {
    final ref = 'BBS-270104-101';
    await alice.book(ref, slot);
    final booking = alice.bookings.byRef(ref)!;
    final storageUrl =
        'https://firebasestorage.googleapis.com/v0/b/example/o/receipt?alt=media';
    final withReceipt = booking.withPayment(
      booking.deposit.copyWith(
        receiptFileName: 'receipt.pdf',
        receiptBytes: Uint8List.fromList('%PDF-1.4'.codeUnits),
        receiptStoragePath: storageUrl,
      ),
    );

    final localCopy = StudioRepository.bookingFromJson(
      StudioRepository.bookingToJson(withReceipt),
    );
    expect(localCopy.deposit.receiptStoragePath, storageUrl);

    final firestoreCopy = bookingToFirestore(
      withReceipt,
      alice.mine.byRef(ref)!,
      uid: 'alice',
      slotKeys: const [],
    );
    final remoteDeposit = (firestoreCopy['deposit'] as Map)
        .cast<String, Object?>();
    expect(remoteDeposit.containsKey('receiptStoragePath'), isFalse);
    expect(remoteDeposit.containsKey('receiptBytes'), isFalse);
  });

  test(
    'cash rejection reaches customer and releases slot without cancelling',
    () async {
      const ref = 'BBS-270104-101';
      await alice.book(ref, slot);
      await _settle();
      await admin.repo.transitionPaymentStatus(
        bookingRef: ref,
        stage: PaymentStage.deposit,
        nextStatus: PaymentStatus.rejected,
        actor: 'Admin',
        note: 'Cash not received',
      );
      await _settle();
      final booking = alice.mine.paymentsOf(ref)!;
      expect(customerStatus(booking), CustomerStatus.rejected);
      expect(booking.current.rejectionNote, 'Cash not received');
      expect((await bob.book('BBS-270104-102', slot)).success, isTrue);
    },
  );

  test(
    'QR rejection keeps the slot and replacement receipt reaches admin',
    () async {
      const ref = 'BBS-270104-101';
      await alice.repo.createBookingAtomic(
        draft: BookingDraft(
          ref: ref,
          package: samplePackages.first,
          when: slot,
        ),
        method: PaymentMethod.qrCode,
        receiptBytes: _sampleJpeg(40),
        receiptFileName: 'first.jpg',
      );
      await _settle();
      await admin.repo.transitionPaymentStatus(
        bookingRef: ref,
        stage: PaymentStage.deposit,
        nextStatus: PaymentStatus.rejected,
        actor: 'Admin',
        note: 'Wrong amount',
      );
      await _settle();
      expect(alice.mine.paymentsOf(ref)!.current.rejectionNote, 'Wrong amount');
      expect(admin.repo.bookingsOnDate(slot).single.ref, ref);
      expect(bob.repo.isSlotAvailable(slot, '10:00 AM'), isFalse);
      alice.mine.submitPayment(
        ref,
        PaymentStage.deposit,
        PaymentMethod.qrCode,
        receiptBytes: _sampleJpeg(200),
        receiptFileName: 'correct.jpg',
      );
      await _settle();
      final payment = admin.bookings.byRef(ref)!.current;
      expect(payment.status, PaymentStatus.pendingVerification);
      expect(payment.receiptFileName, 'correct.jpg');
    },
  );

  test('cancelling a booking frees the time for others', () async {
    final ref = 'BBS-270104-101';
    await alice.book(ref, slot);
    await _settle();

    admin.repo.cancelBooking(ref);
    await _settle();
    await _settle();

    final doc = await db.collection('bookings').doc(ref).get();
    for (final k in (doc.data()!['slotKeys'] as List).cast<String>()) {
      final lock = await db.collection('slotLocks').doc(k).get();
      expect(lock.data()!['active'], isFalse);
    }
    expect((await bob.book('BBS-270104-102', slot)).success, isTrue);
  });

  test('a customer cancelling their own booking frees the time', () async {
    final ref = 'BBS-270104-103';
    await alice.book(ref, slot);
    await _settle();

    alice.repo.cancelBooking(
      ref,
      actor: 'Alice',
      note: 'Cancelled by customer',
    );
    await _settle();
    await _settle();

    final doc = await db.collection('bookings').doc(ref).get();
    expect((doc.data()!['deposit'] as Map)['status'], 'cancelled');
    for (final k in (doc.data()!['slotKeys'] as List).cast<String>()) {
      final lock = await db.collection('slotLocks').doc(k).get();
      expect(lock.data()!['active'], isFalse);
    }
    expect((await bob.book('BBS-270104-104', slot)).success, isTrue);
  });

  test('signing out clears the bookings from the phone', () async {
    await alice.book('BBS-270104-101', slot);
    await _settle();
    alice.auth.signOut();
    await _settle();
    expect(alice.bookings.bookings, isEmpty);
  });

  test('the payment screen hold does not block its own booking', () async {
    // The payment screen holds the slot first, then books it.
    expect(
      alice.repo.tryReserveSlot(
        'BBS-270104-101',
        slot,
        '10:00 AM',
        duration: const Duration(hours: 2),
      ),
      isTrue,
    );
    // Pressing Pay a second time must not trip over the first hold.
    expect(
      alice.repo.tryReserveSlot(
        'BBS-270104-101',
        slot,
        '10:00 AM',
        duration: const Duration(hours: 2),
      ),
      isTrue,
    );
    expect((await alice.book('BBS-270104-101', slot)).success, isTrue);
  });

  test('a QR booking saves its receipt and the admin can open it', () async {
    final ref = 'BBS-270104-103';
    final receipt = _sampleJpeg();
    final result = await alice.repo.createBookingAtomic(
      draft: BookingDraft(ref: ref, package: samplePackages.first, when: slot),
      method: PaymentMethod.qrCode,
      receiptBytes: receipt,
      receiptFileName: 'receipt.jpg',
    );
    expect(result.success, isTrue);
    await _settle();

    final stored = await db.doc('bookings/$ref/receipts/deposit').get();
    expect(stored.exists, isTrue);
    expect(stored.data()!['fileName'], 'receipt.jpg');
    expect(admin.bookings.byRef(ref)!.deposit.receiptBytes, receipt);
  });

  test('a balance receipt uploaded later is saved too', () async {
    final ref = 'BBS-270104-101';
    await alice.book(ref, slot);
    await _settle();
    alice.mine.submitPayment(
      ref,
      PaymentStage.deposit,
      PaymentMethod.qrCode,
      receiptBytes: _sampleJpeg(),
      receiptFileName: 'deposit.jpg',
    );
    await _settle();
    final stored = await db.doc('bookings/$ref/receipts/deposit').get();
    expect(stored.data()!['fileName'], 'deposit.jpg');
  });

  test('a large photo is shrunk to fit in Firestore', () async {
    // Random noise, like a detailed photo, so the PNG is several MB.
    final random = Random(1);
    final photo = img.Image(width: 1500, height: 2000);
    for (final p in photo) {
      p
        ..r = random.nextInt(256)
        ..g = random.nextInt(256)
        ..b = random.nextInt(256);
    }
    final png = Uint8List.fromList(img.encodePng(photo));
    expect(png.lengthInBytes, greaterThan(FirestoreReceipts.maxStoredBytes));
    final shrunk = await shrinkReceipt(png);
    expect(shrunk.contentType, 'image/jpeg');
    expect(
      shrunk.bytes.lengthInBytes,
      lessThanOrEqualTo(FirestoreReceipts.maxStoredBytes),
    );
  });

  test('a large PDF receipt is refused with a clear message', () async {
    final pdf = _oversizedValidPdf();
    final result = await alice.repo.createBookingAtomic(
      draft: BookingDraft(
        ref: 'BBS-270104-104',
        package: samplePackages.first,
        when: slot,
      ),
      method: PaymentMethod.qrCode,
      receiptBytes: pdf,
      receiptFileName: 'receipt.pdf',
    );
    expect(result.success, isFalse);
    expect(result.errorMessage, contains('PDF receipt is too large'));
    expect(alice.bookings.byRef('BBS-270104-104'), isNull);
  });

  test('a corrupted image receipt is refused with a clear message', () async {
    final broken = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);
    final result = await alice.repo.createBookingAtomic(
      draft: BookingDraft(
        ref: 'BBS-270104-105',
        package: samplePackages.first,
        when: slot,
      ),
      method: PaymentMethod.qrCode,
      receiptBytes: broken,
      receiptFileName: 'broken.jpg',
    );
    expect(result.success, isFalse);
    expect(result.errorMessage, contains('broken or corrupted'));
    expect(alice.bookings.byRef('BBS-270104-105'), isNull);
  });

  test('a cash booking ignores any stray receipt bytes', () async {
    final ref = 'BBS-270104-106';
    final result = await alice.repo.createBookingAtomic(
      draft: BookingDraft(ref: ref, package: samplePackages.first, when: slot),
      method: PaymentMethod.cash,
      receiptBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]),
      receiptFileName: 'broken.jpg',
    );
    expect(result.success, isTrue);
    await _settle();
    expect(alice.bookings.byRef(ref)!.deposit.receiptBytes, isNull);
    expect(
      (await db.doc('bookings/$ref/receipts/deposit').get()).exists,
      isFalse,
    );
  });

  Future<ReceiptDocData> copyOf(String ref) async =>
      (await db.collection('bookings').doc(ref).get()).data()!;

  Future<void> addOld(
    Map<String, dynamic> data,
    String ref, {
    String deposit = 'unpaid',
    bool completed = false,
  }) => db.collection('bookings').doc(ref).set({
    ...data,
    'session': {
      ...(data['session'] as Map),
      'when': DateTime(2026, 1, 5, 10).toIso8601String(),
    },
    'deposit': {...(data['deposit'] as Map), 'status': deposit},
    'isCompleted': completed,
  });

  test(
    'the admin keeps recent bookings and old ones waiting for review',
    () async {
      await alice.book('BBS-270104-201', slot);
      await _settle();
      final data = await copyOf('BBS-270104-201');
      await addOld(data, 'OLD-UNPAID');
      await addOld(data, 'OLD-REVIEW', deposit: 'pendingVerification');
      await _settle();

      expect(admin.bookings.byRef('BBS-270104-201'), isNotNull);
      expect(admin.bookings.byRef('OLD-REVIEW'), isNotNull);
      expect(admin.bookings.byRef('OLD-UNPAID'), isNull);
      // Customers still see all of their own bookings.
      expect(alice.bookings.byRef('OLD-UNPAID'), isNotNull);
    },
  );

  test('admin pages older sessions by UID, including identical dates, without duplicates', () async {
    await alice.book('BBS-270104-201', slot);
    await _settle();
    final data = await copyOf('BBS-270104-201');
    for (var i = 0; i <= FirestoreBookingSync.historyPageSize; i++) {
      await addOld(data, 'ARCHIVE-$i', deposit: 'paid', completed: true);
    }
    await addOld(
      {...data, 'customerUid': 'bob'},
      'BOB-OLD',
      deposit: 'cancelled',
    );
    expect(alice.repo.loadHistory, isNull);
    expect(admin.bookings.byRef('ARCHIVE-0'), isNull);
    final load = admin.repo.loadHistory!;
    expect(await load(uid: 'alice'), isTrue);
    await _settle();
    expect(
      admin.bookings.bookings.where((b) => b.ref.startsWith('ARCHIVE-')).length,
      FirestoreBookingSync.historyPageSize,
    );
    expect(await load(uid: 'alice'), isFalse);
    await _settle();
    expect(admin.bookings.byRef('BOB-OLD'), isNull);
    expect(
      admin.bookings.bookings.length,
      FirestoreBookingSync.historyPageSize + 2,
    );
    expect(await load(ref: 'BOB-OLD'), isTrue);
    await _settle();
    expect(
      admin.bookings.byRef('BOB-OLD')!.deposit.status,
      PaymentStatus.cancelled,
    );
    expect(await load(ref: 'MISSING'), isFalse);
    await db.collection('bookings').doc('BOB-OLD').update({
      'customerName': 'Updated customer',
    });
    await _settle();
    expect(admin.bookings.byRef('BOB-OLD')!.customerName, 'Updated customer');
    expect(await load(), isTrue);
    await _settle();
    expect(
      admin.bookings.bookings.length,
      FirestoreBookingSync.historyPageSize + 3,
    );
  });

  test(
    'first booking date is independent of which pages have loaded',
    () async {
      await alice.book('BBS-270104-201', slot);
      await _settle();
      final data = await copyOf('BBS-270104-201');
      final first = DateTime(2023, 2, 1);
      await addOld(
        {
          ...data,
          'createdAt': Timestamp.fromDate(first),
          'history': [
            {
              'action': 'Booking requested',
              'timestamp': first.toIso8601String(),
              'actor': 'Alice',
            },
          ],
        },
        'OLD-FIRST',
        deposit: 'paid',
        completed: true,
      );
      expect(await admin.repo.firstBookingDate!('alice'), first);
      expect(admin.bookings.byRef('OLD-FIRST'), isNull);
    },
  );

  test('dashboard totals still count bookings the admin phone skips', () async {
    await alice.book('BBS-270104-202', slot);
    await _settle();
    final data = await copyOf('BBS-270104-202');
    await addOld(data, 'OLD-1');
    await addOld(data, 'OLD-DONE', deposit: 'paid', completed: true);
    await addOld(data, 'OLD-CANCELLED', deposit: 'cancelled');
    await admin.sync.refreshCounts();

    final counts = admin.repo.remoteBookingCounts!;
    expect(counts.total, 3);
    expect(counts.completed, 1);
    expect(admin.bookings.byRef('OLD-DONE'), isNull);
  });

  test('slot locks for sessions that are over are ignored', () async {
    final past = DateTime.utc(2026, 1, 5, 2);
    final future = DateTime.utc(2027, 3, 1, 2);
    final locks = db.collection('slotLocks');
    await locks.doc('past').set({
      'active': true,
      'bookingRef': 'P',
      'startUtc': Timestamp.fromDate(past),
      'endUtc': Timestamp.fromDate(past.add(const Duration(hours: 1))),
    });
    await locks.doc('future').set({
      'active': true,
      'bookingRef': 'F',
      'startUtc': Timestamp.fromDate(future),
      'endUtc': Timestamp.fromDate(future.add(const Duration(hours: 1))),
    });
    await locks.doc('released').set({
      'active': false,
      'bookingRef': 'R',
      'startUtc': Timestamp.fromDate(future),
      'endUtc': Timestamp.fromDate(future.add(const Duration(hours: 1))),
    });
    await _settle();

    expect(bob.repo.remoteSlotLocks.map((l) => l.bookingRef), ['F']);
  });

  test('the admin phone cancels unpaid cash bookings past 24 hours', () async {
    final ref = 'BBS-270104-301';
    await alice.book(ref, slot);
    await _settle();
    expect(
      (await db.collection('bookings').doc(ref).get())
          .data()!['deposit']['status'],
      'unpaid',
    );

    // Two days later: alice's own phone never cancels anything...
    final later = DateTime.now().add(const Duration(days: 2));
    final alicePhone = _Phone(db, _Auth('alice'), clock: () => later);
    await alicePhone.start();
    expect(alicePhone.sync.maybeExpireOverdue(force: true), isEmpty);

    // ...but the admin phone does, as soon as it has the latest data.
    final adminLater = _Phone(
      db,
      _Auth('admin2', admin: true),
      clock: () => later,
    );
    await adminLater.start();
    await _settle();

    final doc = await db.collection('bookings').doc(ref).get();
    expect(doc.data()!['deposit']['status'], 'cancelled');
    for (final k in (doc.data()!['slotKeys'] as List).cast<String>()) {
      final lock = await db.collection('slotLocks').doc(k).get();
      expect(lock.data()!['active'], isFalse);
    }
    expect(
      adminLater.bookings.byRef(ref)!.history.last.note,
      contains('Cancelled automatically'),
    );
    // Checking again soon after does nothing.
    expect(adminLater.sync.maybeExpireOverdue(), isEmpty);

    await alicePhone.stop();
    await adminLater.stop();
  });

  test('a booking that is not overdue is left alone', () async {
    final ref = 'BBS-270104-302';
    await alice.book(ref, slot);
    await _settle();

    expect(admin.sync.maybeExpireOverdue(force: true), isEmpty);
    final doc = await db.collection('bookings').doc(ref).get();
    expect(doc.data()!['deposit']['status'], 'unpaid');
  });

  test('slot keys cover half-hours up to, but excluding, the end', () {
    final start = DateTime.utc(2027, 1, 4, 2, 30);
    expect(slotKeysFor(start, start.add(const Duration(minutes: 90))), [
      '2027-01-04T02:30',
      '2027-01-04T03:00',
      '2027-01-04T03:30',
    ]);
  });
}
