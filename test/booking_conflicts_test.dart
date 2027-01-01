import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_rules.dart';
import 'package:pbs_pawsitivecode/core/state/firestore_booking_sync.dart';
import 'package:pbs_pawsitivecode/core/state/save_tracker.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repository.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

class _Auth extends ChangeNotifier {
  _Auth(this.uid, {this.admin = false});
  final String uid;
  final bool admin;
}

/// One phone running the app against the shared pretend Firestore.
class _Phone {
  _Phone(FakeFirebaseFirestore db, _Auth auth) {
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
    );
  }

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

  /// Approves (paid) or rejects the deposit, as the payment screen does.
  Future<void> decide(String ref, PaymentStatus status) async {
    final p = bookings.byRef(ref)!.deposit;
    await repo.transitionPaymentStatus(
      bookingRef: ref,
      stage: PaymentStage.deposit,
      nextStatus: status,
      actor: 'Admin',
      note: status == PaymentStatus.rejected ? 'Cash not received' : null,
      receivedAmount: status == PaymentStatus.paid ? p.amount : null,
      receivedAt: status == PaymentStatus.paid ? DateTime.now() : null,
    );
  }
}

AdminBooking _booking({
  PaymentStatus deposit = PaymentStatus.pendingVerification,
  List<BookingHistoryEntry> history = const [],
}) => AdminBooking(
  ref: 'BBS-1',
  customerName: 'Aina',
  packageName: 'Maternity',
  total: 600,
  dateLabel: '4 Feb 2027',
  sortKey: 1,
  dueKey: 1,
  balanceDue: '28 Jan 2027',
  deposit: PaymentReview(
    bookingRef: 'BBS-1',
    customerName: 'Aina',
    email: 'aina@example.com',
    method: PaymentMethod.qrCode,
    stage: PaymentStage.deposit,
    amount: 180,
    status: deposit,
  ),
  balance: const PaymentReview(
    bookingRef: 'BBS-1',
    customerName: 'Aina',
    email: 'aina@example.com',
    method: PaymentMethod.qrCode,
    stage: PaymentStage.balance,
    amount: 420,
    status: PaymentStatus.unpaid,
  ),
  history: history,
);

void main() {
  group('checkNotStale', () {
    test('refuses a decision made from an out-of-date status', () {
      final before = _booking();
      final after = _booking(deposit: PaymentStatus.rejected);
      final remote = StudioRepository.bookingToJson(
        _booking(deposit: PaymentStatus.paid),
      );
      expect(
        () => FirestoreBookingSync.checkNotStale(before, after, remote),
        throwsA(
          isA<SaveConflict>().having(
            (e) => e.message,
            'message',
            contains('already updated on another device'),
          ),
        ),
      );
    });

    test('allows a decision when the server still has the same status', () {
      final before = _booking();
      final after = _booking(deposit: PaymentStatus.paid);
      final remote = StudioRepository.bookingToJson(before);
      FirestoreBookingSync.checkNotStale(before, after, remote);
    });

    test('ignores payments this change did not touch', () {
      final before = _booking();
      final after = _booking();
      final remote = StudioRepository.bookingToJson(
        _booking(deposit: PaymentStatus.paid),
      );
      FirestoreBookingSync.checkNotStale(before, after, remote);
    });
  });

  test('history from another device is kept and new entries are added', () {
    final a = {'action': 'Booked'};
    final b = {'action': 'Reminder sent by another admin'};
    final c = {'action': 'Deposit approved'};
    expect(FirestoreBookingSync.mergeHistory([a, b], [a], [a, c]), [a, b, c]);
    // Saving the same entry twice does not duplicate it.
    expect(FirestoreBookingSync.mergeHistory([a, c], [a], [a, c]), [a, c]);
  });

  group('two admins deciding the same payment', () {
    const ref = 'BBS-270104-201';
    late FakeFirebaseFirestore db;
    late _Phone customer;
    late _Phone adminA;
    late _Phone adminB;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = FakeFirebaseFirestore();
      customer = _Phone(db, _Auth('aina'));
      adminA = _Phone(db, _Auth('admin-a', admin: true));
      adminB = _Phone(db, _Auth('admin-b', admin: true));
      await customer.start();
      await adminA.start();
      await adminB.start();
      final booked = await customer.repo.createBookingAtomic(
        draft: BookingDraft(
          ref: ref,
          package: samplePackages.first,
          // A Monday at 10:00, inside the default working hours.
          when: DateTime(2027, 2, 1, 10),
        ),
        method: PaymentMethod.cash,
      );
      expect(booked.success, isTrue, reason: booked.errorMessage);
      await _settle();
      await _settle();
      expect(adminA.bookings.byRef(ref), isNotNull);
      expect(adminB.bookings.byRef(ref), isNotNull);
    });

    tearDown(() async {
      await customer.stop();
      await adminA.stop();
      await adminB.stop();
    });

    for (final (first, second) in [
      (PaymentStatus.paid, PaymentStatus.rejected),
      (PaymentStatus.rejected, PaymentStatus.paid),
    ]) {
      test('${first.name} first, then an out-of-date ${second.name}', () async {
        // Device B still shows the copy both admins opened.
        final stale = adminB.bookings.bookings;
        await adminA.decide(ref, first);
        await expectLater(adminA.bookings.whenSaved(ref), completes);
        await _settle();
        // Act on B before its screen has caught up with A's decision.
        adminB.bookings.replaceAll(stale);
        await adminB.decide(ref, second);
        await expectLater(
          adminB.bookings.whenSaved(ref),
          throwsA(isA<SaveConflict>()),
        );
        await _settle();
        await _settle();

        final doc = (await db.collection('bookings').doc(ref).get()).data()!;
        expect((doc['deposit'] as Map)['status'], first.name);
        final actions = [
          for (final h in doc['history'] as List) (h as Map)['action'],
        ];
        expect(actions.where((a) => '$a'.contains('Deposit')), hasLength(1));
        // Both phones end up showing the winning decision.
        expect(adminA.bookings.byRef(ref)!.deposit.status, first);
        expect(adminB.bookings.byRef(ref)!.deposit.status, first);
      });
    }
  });
}
