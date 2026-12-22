import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../features/admin/models/admin_booking.dart';
import '../../features/admin/models/payment_review.dart';
import '../../features/customer/models/my_booking.dart';
import 'firestore_studio_sync.dart';
import 'studio_repository.dart';

/// Keeps bookings in step with Firestore.
///
/// * The admin receives every booking; a customer only their own (the
///   security rules enforce this too).
/// * A new booking is created in one transaction together with a lock for
///   each hour it covers (`slotLocks`), so two customers can never book the
///   same time, even at the same moment on different phones.
/// * Changes to an existing booking (receipt uploaded, approved, rejected,
///   reminder sent, cancelled...) are written as they happen. Cancelling a
///   booking frees its slot again.
///
/// Firestore layout:
/// ```
/// bookings/{ref}     the booking (same fields the app saves on the phone)
///                    + customerUid, session {when, location, note, ...},
///                      slotKeys, createdAt
/// slotLocks/{hour}   active, bookingRef, startUtc, endUtc
/// ```
/// Receipt bytes are stored in Cloud Storage, not in Firestore documents.
class FirestoreBookingSync {
  FirestoreBookingSync({
    required this.repository,
    required FirebaseFirestore firestore,
    required this.currentUid,
    required this.isAdmin,
    this.authChanges,
  }) : _db = firestore;

  final StudioRepository repository;
  final FirebaseFirestore _db;

  /// The signed-in user's id, or null when nobody is signed in.
  final String? Function() currentUid;

  /// Whether the signed-in user is the studio admin.
  final bool Function() isAdmin;

  /// Notifies when someone signs in or out.
  final Listenable? authChanges;

  /// The last error from reading or saving.
  final ValueNotifier<Object?> lastError = ValueNotifier<Object?>(null);

  StreamSubscription<Object?>? _bookingsSub;
  StreamSubscription<Object?>? _locksSub;
  String? _listeningAs; // 'admin', a customer uid, or null

  BookingStore get _store => repository.bookings;
  MyBookingStore get _mine => repository.customerBookings;

  CollectionReference<Map<String, dynamic>> get _bookings =>
      _db.collection('bookings');
  CollectionReference<Map<String, dynamic>> get _locks =>
      _db.collection('slotLocks');

  void start() {
    repository.remoteCreateBooking = _create;
    _store.onUpdated = (before, after) => unawaited(_update(before, after));
    authChanges?.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  Future<void> dispose() async {
    authChanges?.removeListener(_onAuthChanged);
    await _bookingsSub?.cancel();
    await _locksSub?.cancel();
    _bookingsSub = null;
    _locksSub = null;
    repository.remoteCreateBooking = null;
    _store.onUpdated = null;
  }

  void _onError(Object error) {
    lastError.value = error;
    debugPrint('Booking sync failed: $error');
  }

  // ---------------------------------------------------------------- reading

  void _onAuthChanged() {
    final uid = currentUid();
    final who = uid == null ? null : (isAdmin() ? 'admin' : uid);
    if (who == _listeningAs) return;
    _listeningAs = who;

    unawaited(_bookingsSub?.cancel());
    unawaited(_locksSub?.cancel());
    _bookingsSub = null;
    _locksSub = null;

    if (who == null) {
      // Signed out: don't leave the last person's bookings on screen.
      _apply(const []);
      repository.setRemoteSlotLocks(const []);
      return;
    }

    final query = who == 'admin'
        ? _bookings
        : _bookings.where('customerUid', isEqualTo: uid);
    _bookingsSub = query.snapshots().listen((snap) {
      if (snap.docs.isEmpty && snap.metadata.isFromCache) return;
      _apply(snap.docs);
    }, onError: _onError);

    _locksSub = _locks
        .where('active', isEqualTo: true)
        .snapshots()
        .listen(_onLocks, onError: _onError);
  }

  void _apply(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final admin = <AdminBooking>[];
    final mine = <MyBooking>[];
    for (final doc in docs) {
      try {
        final data = doc.data();
        var booking = StudioRepository.bookingFromJson({
          ...data,
          'ref': doc.id,
        });
        booking = _keepLocalReceipts(booking);
        admin.add(booking);
        mine.add(myBookingFromFirestore(doc.id, data, booking));
      } catch (error) {
        debugPrint('Skipping booking ${doc.id}: $error');
      }
    }
    admin.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    _mine.replaceAll(mine);
    _store.replaceAll(admin);
    lastError.value = null;
  }

  /// Receipt images aren't in Firestore yet, so keep any this phone already
  /// has rather than wiping them when Firestore sends an update.
  AdminBooking _keepLocalReceipts(AdminBooking remote) {
    final local = _store.byRef(remote.ref);
    if (local == null) return remote;
    var result = remote;
    for (final stage in PaymentStage.values) {
      final r = result.paymentFor(stage);
      final l = local.paymentFor(stage);
      if (r.receiptBytes == null &&
          l.receiptBytes != null &&
          r.receiptFileName == l.receiptFileName) {
        result = result.withPayment(r.copyWith(receiptBytes: l.receiptBytes));
      }
    }
    return result;
  }

  void _onLocks(QuerySnapshot<Map<String, dynamic>> snap) {
    final locks = <RemoteSlotLock>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final start = d['startUtc'];
      final end = d['endUtc'];
      final ref = d['bookingRef'];
      if (start is Timestamp && end is Timestamp && ref is String) {
        locks.add(
          RemoteSlotLock(
            bookingRef: ref,
            start: start.toDate(),
            end: end.toDate(),
          ),
        );
      }
    }
    repository.setRemoteSlotLocks(locks);
  }

  // ---------------------------------------------------------------- writing

  /// Creates [ref] (already added on this phone) in Firestore. Returns null
  /// on success, or a message for the customer when the time is taken.
  Future<String?> _create(String ref, Duration duration) async {
    final uid = currentUid();
    if (uid == null) {
      return 'Please sign in again before booking.';
    }
    final booking = _store.byRef(ref);
    final session = _mine.byRef(ref);
    if (booking == null || session == null) {
      debugPrint(
        'Cannot sync booking $ref: '
        'booking=${booking != null}, session=${session != null}',
      );
      return 'Could not load your booking details. Please try again.';
    }
    final start = session.when;
    final end = start.add(duration);
    final keys = slotKeysFor(start, end);

    try {
      if (Firebase.apps.isNotEmpty) {
        await _uploadReceipt(booking, uid, PaymentStage.deposit);
      }
      await _db.runTransaction((tx) async {
        final bookingDoc = _bookings.doc(ref);
        if ((await tx.get(bookingDoc)).exists) {
          throw const _Taken('ref');
        }
        final lockDocs = [for (final k in keys) _locks.doc(k)];
        for (final lockDoc in lockDocs) {
          final lock = await tx.get(lockDoc);
          if (lock.exists && lock.data()?['active'] == true) {
            throw const _Taken('slot');
          }
        }
        for (final lockDoc in lockDocs) {
          tx.set(lockDoc, {
            'active': true,
            'bookingRef': ref,
            'startUtc': Timestamp.fromDate(start),
            'endUtc': Timestamp.fromDate(end),
          });
        }
        tx.set(
          bookingDoc,
          bookingToFirestore(booking, session, uid: uid, slotKeys: keys),
        );
      });
      lastError.value = null;
      return null;
    } on _Taken catch (taken) {
      return taken.what == 'slot'
          ? 'That time was just taken.'
          : 'Something went wrong with the booking number. Please try again.';
    } on FirebaseException catch (error) {
      _onError(error);
      // Another customer's booking with the same number can't be read.
      if (error.code == 'permission-denied') {
        return 'Something went wrong with the booking number. Please try again.';
      }
      return 'Could not save your booking. Check your internet and try again.';
    } catch (error) {
      _onError(error);
      return 'Could not save your booking. Check your internet and try again.';
    }
  }

  /// Writes only the parts of the booking that changed.
  Future<void> _update(AdminBooking before, AdminBooking after) async {
    final uid = currentUid();
    if (uid == null) return;
    try {
      if (Firebase.apps.isNotEmpty) {
        for (final stage in PaymentStage.values) {
          final previous = before.paymentFor(stage);
          final current = after.paymentFor(stage);
          if (current.receiptBytes != null &&
              (previous.receiptFileName != current.receiptFileName ||
                  !listEquals(previous.receiptBytes, current.receiptBytes))) {
            await _uploadReceipt(after, uid, stage);
          }
        }
      }

      final old = _withoutReceiptData(StudioRepository.bookingToJson(before));
      final now = _withoutReceiptData(StudioRepository.bookingToJson(after));
      final changes = <String, Object?>{
        for (final key in now.keys)
          if (!_deepEquals(old[key], now[key])) key: now[key],
      };
      if (changes.isEmpty) return;

      final batch = _db.batch();
      batch.update(_bookings.doc(after.ref), changes);

      // A cancelled booking frees its time slot (only the admin may do this).
      final wasCancelled = _isCancelled(before);
      if (!wasCancelled && _isCancelled(after) && isAdmin()) {
        final doc = await _bookings.doc(after.ref).get();
        for (final key in (doc.data()?['slotKeys'] as List? ?? const [])) {
          if (key is String) {
            batch.update(_locks.doc(key), {'active': false});
          }
        }
      }
      await batch.commit();
      lastError.value = null;
    } catch (error) {
      _onError(error);
    }
  }

  Future<void> _uploadReceipt(
    AdminBooking booking,
    String customerUid,
    PaymentStage stage,
  ) async {
    final payment = booking.paymentFor(stage);
    final bytes = payment.receiptBytes;
    if (bytes == null) return;

    final extension = _receiptFileExtension(payment.receiptFileName);
    if (extension == null) {
      throw StateError(
        'The payment receipt file type could not be determined.',
      );
    }

    final path = await FirestoreStudioSync.instance.uploadReceipt(
      customerUid: customerUid,
      bookingRef: booking.ref,
      stage: stage,
      bytes: bytes,
      extension: extension,
    );
    if (path == null) {
      throw StateError('The payment receipt could not be saved to storage.');
    }
  }

  String? _receiptFileExtension(String? fileName) {
    if (fileName == null || fileName.isEmpty) return null;
    final name = fileName.split('?').first.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot < 0) return null;
    final extension = name.substring(dot + 1).toLowerCase();
    return switch (extension) {
      'pdf' || 'png' || 'jpg' || 'jpeg' => extension,
      _ => null,
    };
  }

  static bool _isCancelled(AdminBooking b) =>
      b.deposit.status == PaymentStatus.cancelled ||
      b.balance.status == PaymentStatus.cancelled;

  static bool _deepEquals(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final k in a.keys) {
        if (!b.containsKey(k) || !_deepEquals(a[k], b[k])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }
}

class _Taken implements Exception {
  const _Taken(this.what);
  final String what;
}

/// The booking JSON without receipt bytes or Storage references.
Map<String, Object?> _withoutReceiptData(Map<String, Object?> json) => {
  ...json,
  for (final stage in const ['deposit', 'balance'])
    if (json[stage] is Map)
      stage: {...(json[stage] as Map).cast<String, Object?>()}
        ..remove('receiptBytes')
        ..remove('receiptStoragePath'),
};

/// One lock per hour the session touches, e.g. `2026-12-25T01` (UTC).
@visibleForTesting
List<String> slotKeysFor(DateTime start, DateTime end) {
  final keys = <String>[];
  var hour = DateTime.utc(
    start.toUtc().year,
    start.toUtc().month,
    start.toUtc().day,
    start.toUtc().hour,
  );
  final endUtc = end.toUtc();
  while (hour.isBefore(endUtc)) {
    keys.add(hour.toIso8601String().substring(0, 13));
    hour = hour.add(const Duration(hours: 1));
  }
  return keys;
}

@visibleForTesting
Map<String, Object?> bookingToFirestore(
  AdminBooking booking,
  MyBooking session, {
  required String uid,
  required List<String> slotKeys,
}) => {
  ..._withoutReceiptData(StudioRepository.bookingToJson(booking)),
  'customerUid': uid,
  'session': {
    'when': session.when.toIso8601String(),
    'location': session.location,
    'locationLatitude': session.locationLatitude,
    'locationLongitude': session.locationLongitude,
    'note': session.note,
  },
  'slotKeys': slotKeys,
  'createdAt': FieldValue.serverTimestamp(),
};

@visibleForTesting
MyBooking myBookingFromFirestore(
  String ref,
  Map<String, dynamic> data,
  AdminBooking booking,
) {
  final session = (data['session'] as Map?)?.cast<String, Object?>() ?? {};
  final when =
      DateTime.tryParse(session['when'] as String? ?? '') ??
      booking.sessionDate ??
      DateTime.now();
  return MyBooking(
    ref: ref,
    when: when,
    location: session['location'] as String? ?? 'Miri',
    locationLatitude: (session['locationLatitude'] as num?)?.toDouble(),
    locationLongitude: (session['locationLongitude'] as num?)?.toDouble(),
    note: session['note'] as String?,
  );
}
