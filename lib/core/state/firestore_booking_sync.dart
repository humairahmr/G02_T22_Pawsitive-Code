import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../features/admin/models/admin_booking.dart';
import '../../features/admin/models/payment_review.dart';
import '../../features/customer/models/my_booking.dart';
import 'firestore_receipts.dart';
import 'save_tracker.dart';
import 'studio_repository.dart';

/// Keeps bookings in step with Firestore.
///
/// * The admin can page through older bookings; a customer only their own (the
///   security rules enforce this too).
/// * A new booking is created in one transaction together with a lock for
///   each half-hour it covers (`slotLocks`), so two customers can never book the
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
/// slotLocks/{utcSlot} active, bookingRef, startUtc, endUtc
/// ```
/// Receipt images are stored in `bookings/{ref}/receipts/{stage}` (see
/// [FirestoreReceipts]); the free Spark plan has no Cloud Storage.
class FirestoreBookingSync {
  FirestoreBookingSync({
    required this.repository,
    required FirebaseFirestore firestore,
    required this.currentUid,
    required this.isAdmin,
    this.authChanges,
    DateTime Function()? clock,
  }) : _db = firestore,
       _clock = clock ?? DateTime.now;

  /// At startup the admin phone loads bookings whose session is at most this long
  /// ago (plus any older booking with a receipt waiting for review), so it
  /// doesn't download years of bookings every time it opens.
  static const recentWindow = Duration(days: 60);

  /// Slot locks for sessions that ended before this long ago are ignored.
  static const lockGrace = Duration(days: 1);

  /// How often the admin phone checks for unpaid bookings past their
  /// deadline while the app is open. Bookings are also checked each time
  /// fresh data arrives from Firestore, at most this often.
  static const overdueCheckInterval = Duration(minutes: 10);

  final DateTime Function() _clock;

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
  StreamSubscription<Object?>? _attentionSub;
  StreamSubscription<Object?>? _locksSub;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _recentDocs = const [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _attentionDocs = const [];
  Timer? _countsTimer;
  Timer? _overdueTimer;
  DateTime? _lastOverdueCheck;
  bool _haveServerData = false;
  String? _listeningAs; // 'admin', a customer uid, or null
  int _applyGeneration = 0;

  /// Receipts already downloaded, by booking, stage and upload time.
  final Map<String, Uint8List> _receiptCache = {};

  FirestoreReceipts get _receipts => FirestoreReceipts(_db);

  BookingStore get _store => repository.bookings;
  MyBookingStore get _mine => repository.customerBookings;

  CollectionReference<Map<String, dynamic>> get _bookings =>
      _db.collection('bookings');
  CollectionReference<Map<String, dynamic>> get _locks =>
      _db.collection('slotLocks');

  static const historyPageSize = 20;
  final _archive = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
  final _cursors = <String?, QueryDocumentSnapshot<Map<String, dynamic>>>{};
  final _finished = <String?>{};
  final _historySubs = <StreamSubscription<Object?>>[];
  int _epoch = 0;
  late String _cutoff;

  void _clearArchive() {
    _epoch++;
    repository.loadHistory = null;
    repository.firstBookingDate = null;
    for (final sub in _historySubs) {
      unawaited(sub.cancel());
    }
    _historySubs.clear();
    _archive.clear();
    _cursors.clear();
    _finished.clear();
  }

  Future<DateTime?> _firstBookingDate(String uid) async {
    if (_listeningAs != 'admin' || !isAdmin()) {
      throw StateError('Admin required');
    }
    final epoch = _epoch;
    final result = await _bookings
        .where('customerUid', isEqualTo: uid)
        .orderBy('createdAt')
        .limit(1)
        .get(const GetOptions(source: Source.server));
    if (epoch != _epoch || result.docs.isEmpty) return null;
    final data = result.docs.first.data();
    final created = data['createdAt'];
    return StudioRepository.bookingFromJson({
          ...data,
          "ref": result.docs.first.id,
        }).bookedAt ??
        (created is Timestamp ? created.toDate() : null);
  }

  // Exact references bypass pagination. Keep only requested pages live so
  // subsequent recent/receipt snapshots cannot drop or revert older records.
  Future<bool> _loadHistory({String? uid, String? ref}) async {
    if (_listeningAs != 'admin' || !isAdmin()) {
      throw StateError('Admin required');
    }
    final epoch = _epoch;
    Query<Map<String, dynamic>> query = _bookings;
    if (ref != null) {
      if (ref.isEmpty || ref.contains('/')) return false;
      if (_store.byRef(ref) != null) return true;
      query = query.where(FieldPath.documentId, isEqualTo: ref).limit(1);
    } else {
      if (_finished.contains(uid)) return false;
      if (uid != null) query = query.where('customerUid', isEqualTo: uid);
      query = query
          .where('session.when', isLessThan: _cutoff)
          .orderBy('session.when', descending: true);
      final cursor = _cursors[uid];
      if (cursor != null) {
        // The SDK adds the document ID tie-breaker for equal session dates.
        query = query.startAfterDocument(cursor);
      }
      query = query.limit(historyPageSize);
    }
    final page = await query.get(const GetOptions(source: Source.server));
    if (epoch != _epoch) return false;
    if (ref == null) {
      if (page.docs.length < historyPageSize) _finished.add(uid);
      if (page.docs.isNotEmpty) _cursors[uid] = page.docs.last;
    }
    final ids = <String>[];
    for (final doc in page.docs) {
      if (!_archive.containsKey(doc.id)) ids.add(doc.id);
      _archive[doc.id] = doc;
    }
    if (ids.isNotEmpty) {
      _historySubs.add(
        _bookings.where(FieldPath.documentId, whereIn: ids).snapshots().listen((
          snap,
        ) {
          if (epoch != _epoch || snap.metadata.isFromCache) return;
          for (final id in ids) {
            _archive.remove(id);
          }
          for (final doc in snap.docs) {
            _archive[doc.id] = doc;
          }
          unawaited(_apply(_merged()));
        }, onError: _onError),
      );
    }
    if (page.docs.isNotEmpty) await _apply(_merged());
    return ref != null ? page.docs.isNotEmpty : !_finished.contains(uid);
  }

  void start() {
    repository.remoteCreateBooking = _create;
    _store.onUpdated = _update;
    authChanges?.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  Future<void> dispose() async {
    _clearArchive();
    _listeningAs = null;
    _applyGeneration++;
    authChanges?.removeListener(_onAuthChanged);
    await _bookingsSub?.cancel();
    await _attentionSub?.cancel();
    await _locksSub?.cancel();
    _countsTimer?.cancel();
    _overdueTimer?.cancel();
    _bookingsSub = null;
    _attentionSub = null;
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
    _clearArchive();
    _listeningAs = who;

    unawaited(_bookingsSub?.cancel());
    unawaited(_attentionSub?.cancel());
    unawaited(_locksSub?.cancel());
    _countsTimer?.cancel();
    _overdueTimer?.cancel();
    _overdueTimer = null;
    _lastOverdueCheck = null;
    _haveServerData = false;
    _bookingsSub = null;
    _attentionSub = null;
    _locksSub = null;
    _recentDocs = const [];
    _attentionDocs = const [];
    repository.setRemoteBookingCounts(null);

    if (who == null) {
      // Signed out: don't leave the last person's bookings on screen.
      unawaited(_apply(const []));
      repository.setRemoteSlotLocks(const []);
      return;
    }

    final now = _clock();
    if (who == 'admin') {
      final cutoff = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(recentWindow);
      _cutoff = cutoff.toIso8601String();
      repository.loadHistory = _loadHistory;
      repository.firstBookingDate = _firstBookingDate;
      _bookingsSub = _bookings
          .where(
            'session.when',
            isGreaterThanOrEqualTo: cutoff.toIso8601String(),
          )
          .snapshots()
          .listen((snap) {
            if (snap.docs.isEmpty && snap.metadata.isFromCache) return;
            _recentDocs = snap.docs;
            final fromServer = !snap.metadata.isFromCache;
            unawaited(
              _apply(_merged()).then((_) {
                if (fromServer) {
                  _haveServerData = true;
                  _maybeExpireOverdue();
                }
              }),
            );
            _scheduleCounts();
          }, onError: _onError);
      _overdueTimer = Timer.periodic(
        overdueCheckInterval,
        (_) => _maybeExpireOverdue(force: true),
      );
      // Older bookings still need the admin while a receipt waits for review.
      _attentionSub = _bookings
          .where(
            Filter.or(
              Filter('deposit.status', isEqualTo: 'pendingVerification'),
              Filter('balance.status', isEqualTo: 'pendingVerification'),
            ),
          )
          .snapshots()
          .listen((snap) {
            _attentionDocs = snap.docs;
            unawaited(_apply(_merged()));
          }, onError: _onError);
    } else {
      _bookingsSub = _bookings
          .where('customerUid', isEqualTo: uid)
          .snapshots()
          .listen((snap) {
            if (snap.docs.isEmpty && snap.metadata.isFromCache) return;
            unawaited(_apply(snap.docs));
          }, onError: _onError);
    }

    // Only locks for sessions that haven't ended yet; active ones are
    // filtered here, which needs no extra Firestore index.
    _locksSub = _locks
        .where(
          'endUtc',
          isGreaterThanOrEqualTo: Timestamp.fromDate(now.subtract(lockGrace)),
        )
        .snapshots()
        .listen(_onLocks, onError: _onError);
  }

  /// Cancels unpaid bookings that are past their payment deadline (see
  /// [StudioRepository.expireOverdueBookings]). Only the admin phone does
  /// this, and only once it has the latest bookings from Firestore, so a
  /// payment made on another phone is never cancelled by mistake.
  @visibleForTesting
  List<String> maybeExpireOverdue({bool force = false}) =>
      _maybeExpireOverdue(force: force);

  List<String> _maybeExpireOverdue({bool force = false}) {
    if (_listeningAs != 'admin' || !_haveServerData) return const [];
    final now = _clock();
    final last = _lastOverdueCheck;
    if (!force && last != null && now.difference(last) < overdueCheckInterval) {
      return const [];
    }
    _lastOverdueCheck = now;
    final cancelled = repository.expireOverdueBookings(now: now);
    if (cancelled.isNotEmpty) {
      debugPrint('Cancelled overdue bookings: ${cancelled.join(', ')}');
    }
    return cancelled;
  }

  /// Recent bookings plus older ones that still need attention.
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _merged() => {
    ..._archive,
    for (final doc in _recentDocs) doc.id: doc,
    for (final doc in _attentionDocs) doc.id: doc,
  }.values.toList();

  /// Dashboard totals cover all bookings, not just the recent ones the
  /// phone keeps. Firestore counts them without downloading them.
  void _scheduleCounts() {
    _countsTimer?.cancel();
    _countsTimer = Timer(const Duration(seconds: 2), () {
      unawaited(refreshCounts());
    });
  }

  @visibleForTesting
  Future<void> refreshCounts() async {
    if (_listeningAs != 'admin') return;
    try {
      Future<int> count(Query<Map<String, dynamic>> q) async =>
          (await q.count().get()).count ?? 0;
      final results = await Future.wait([
        count(_bookings),
        count(_bookings.where('deposit.status', isEqualTo: 'cancelled')),
        count(_bookings.where('balance.status', isEqualTo: 'cancelled')),
        count(_bookings.where('isCompleted', isEqualTo: true)),
      ]);
      if (_listeningAs != 'admin') return;
      repository.setRemoteBookingCounts(
        BookingCounts(
          total: results[0] - results[1] - results[2],
          completed: results[3],
        ),
      );
    } catch (error) {
      debugPrint('Could not count bookings: $error');
    }
  }

  Future<void> _apply(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    final generation = ++_applyGeneration;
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
        booking = await _withStoredReceipts(booking);
        admin.add(booking);
        mine.add(myBookingFromFirestore(doc.id, data, booking));
      } catch (error) {
        debugPrint('Skipping booking ${doc.id}: $error');
      }
    }
    // A newer update arrived while receipts were downloading: let it win.
    if (generation != _applyGeneration) return;
    admin.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    _mine.replaceAll(mine);
    _store.replaceAll(admin);
    lastError.value = null;
  }

  /// Keeps receipt images this phone already has, so they don't flicker away
  /// when Firestore sends an update.
  AdminBooking _keepLocalReceipts(AdminBooking remote) {
    final local = _store.byRef(remote.ref);
    if (local == null) return remote;
    var result = remote;
    for (final stage in PaymentStage.values) {
      final r = result.paymentFor(stage);
      final l = local.paymentFor(stage);
      if (r.receiptBytes == null &&
          l.receiptBytes != null &&
          r.receiptFileName == l.receiptFileName &&
          r.receiptUploadedAt == l.receiptUploadedAt) {
        result = result.withPayment(r.copyWith(receiptBytes: l.receiptBytes));
      }
    }
    return result;
  }

  /// Downloads receipt images from Firestore that this phone doesn't have
  /// yet (for example, the admin opening a customer's receipt).
  Future<AdminBooking> _withStoredReceipts(AdminBooking booking) async {
    var result = booking;
    for (final stage in PaymentStage.values) {
      final p = result.paymentFor(stage);
      if (p.receiptBytes != null || p.receiptFileName == null) continue;
      final key =
          '${booking.ref}/${stage.name}/${p.receiptUploadedAt?.toIso8601String()}';
      var bytes = _receiptCache[key];
      if (bytes == null) {
        try {
          bytes = (await _receipts.load(booking.ref, stage))?.bytes;
        } catch (error) {
          debugPrint('Could not load receipt $key: $error');
        }
        if (bytes != null) _receiptCache[key] = bytes;
      }
      if (bytes != null) {
        result = result.withPayment(p.copyWith(receiptBytes: bytes));
      }
    }
    return result;
  }

  void _onLocks(QuerySnapshot<Map<String, dynamic>> snap) {
    final locks = <RemoteSlotLock>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      if (d['active'] != true) continue;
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
    final legacyKeys = keys.map((key) => key.substring(0, 13)).toSet();

    // Validate and shrink the receipt first, so a broken or oversized file
    // is explained to the customer before anything is saved.
    Map<String, Object?>? receipt;
    final deposit = booking.paymentFor(PaymentStage.deposit);
    if (deposit.method == PaymentMethod.qrCode &&
        deposit.receiptBytes != null) {
      try {
        receipt = await FirestoreReceipts.prepare(
          deposit.receiptBytes!,
          deposit.receiptFileName,
        );
      } on ReceiptTooLargeException catch (error) {
        return error.message;
      } on InvalidReceiptException catch (error) {
        return error.message;
      }
    }

    try {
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
        // Older bookings use hourly keys. Check their actual session times so
        // a booking ending at 11:30 does not block another starting at 11:30.
        for (final key in legacyKeys) {
          final lock = (await tx.get(_locks.doc(key))).data();
          if (lock == null || lock['active'] != true) continue;
          final lockedStart = lock['startUtc'];
          final lockedEnd = lock['endUtc'];
          if (lockedStart is! Timestamp ||
              lockedEnd is! Timestamp ||
              (start.isBefore(lockedEnd.toDate()) &&
                  lockedStart.toDate().isBefore(end))) {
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
        if (receipt != null) {
          tx.set(_receipts.doc(ref, PaymentStage.deposit), receipt);
        }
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
  ///
  /// Runs as a transaction so two admins cannot both decide the same payment:
  /// if the server's copy no longer matches what this device acted on, the
  /// change is refused with a [SaveConflict] and nothing is written. History
  /// entries are added to the server's list, so entries written by another
  /// device are never lost.
  Future<void> _update(AdminBooking before, AdminBooking after) async {
    final uid = currentUid();
    if (uid == null) return;
    Map<String, dynamic>? latest;
    try {
      final receipts = <PaymentStage, Map<String, Object?>>{};
      for (final stage in PaymentStage.values) {
        final previous = before.paymentFor(stage);
        final current = after.paymentFor(stage);
        if (current.method == PaymentMethod.qrCode &&
            current.receiptBytes != null &&
            (previous.receiptFileName != current.receiptFileName ||
                previous.receiptUploadedAt != current.receiptUploadedAt ||
                !listEquals(previous.receiptBytes, current.receiptBytes))) {
          receipts[stage] = await FirestoreReceipts.prepare(
            current.receiptBytes!,
            current.receiptFileName,
          );
        }
      }

      final old = {
        ..._withoutReceiptData(StudioRepository.bookingToJson(before)),
        'isCompleted': before.isCompleted,
      };
      final now = {
        ..._withoutReceiptData(StudioRepository.bookingToJson(after)),
        'isCompleted': after.isCompleted,
      };
      final changes = <String, Object?>{
        for (final key in now.keys)
          if (!_deepEquals(old[key], now[key])) key: now[key],
      };

      await _db.runTransaction((tx) async {
        final doc = _bookings.doc(after.ref);
        final remote = latest = (await tx.get(doc)).data();
        if (remote != null) {
          checkNotStale(before, after, remote);
          if (changes.containsKey('history')) {
            changes['history'] = mergeHistory(
              remote['history'],
              old['history'],
              now['history'],
            );
          }
        }

        for (final entry in receipts.entries) {
          tx.set(_receipts.doc(after.ref, entry.key), entry.value);
        }
        if (changes.isNotEmpty) tx.update(doc, changes);

        // Keep QR reservations locked while the customer corrects a receipt.
        if (!before.releasesSlot && after.releasesSlot) {
          for (final key in (remote?['slotKeys'] as List? ?? const [])) {
            if (key is String) tx.update(_locks.doc(key), {'active': false});
          }
        }
      });
      lastError.value = null;
    } catch (error) {
      _onError(error);
      // Show what the other device saved instead of this phone's old copy.
      if (error is SaveConflict && latest != null) {
        _showServerCopy(after.ref, latest!);
      }
      // Let the admin screen know, so it can offer to try again.
      rethrow;
    }
  }

  void _showServerCopy(String ref, Map<String, dynamic> data) {
    try {
      final booking = _keepLocalReceipts(
        StudioRepository.bookingFromJson({...data, 'ref': ref}),
      );
      _store.replaceAll([
        for (final b in _store.bookings) b.ref == ref ? booking : b,
      ]);
    } catch (error) {
      debugPrint('Could not show the latest copy of $ref: $error');
    }
  }

  /// Refuses a change made from an out-of-date copy of the booking: a payment
  /// whose status this device changed must still have, on the server, the
  /// status this device saw. The same goes for marking the session completed.
  @visibleForTesting
  static void checkNotStale(
    AdminBooking before,
    AdminBooking after,
    Map<String, dynamic> remote,
  ) {
    for (final stage in PaymentStage.values) {
      final seen = before.paymentFor(stage).status;
      if (after.paymentFor(stage).status == seen) continue;
      final server = (remote[stage.name] as Map?)?['status'];
      if (server != null && server != seen.name) {
        throw SaveConflict(
          'This ${stage.name} payment was already updated on another device. '
          'The latest status is now shown.',
        );
      }
    }
    if (!before.isCompleted &&
        after.isCompleted &&
        remote['isCompleted'] == true) {
      throw const SaveConflict(
        'This booking was already completed on another device.',
      );
    }
  }

  /// The server's history with the entries this change added, in order.
  @visibleForTesting
  static List<Object?> mergeHistory(
    Object? server,
    Object? before,
    Object? after,
  ) {
    final merged = [...?(server as List?)];
    final seen = [...?(before as List?)];
    for (final entry in [...?(after as List?)]) {
      final wasThere = seen.any((e) => _deepEquals(e, entry));
      if (wasThere) continue;
      if (!merged.any((e) => _deepEquals(e, entry))) merged.add(entry);
    }
    return merged;
  }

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

/// One lock per half-hour the session touches, e.g. `2026-12-25T01:30` (UTC).
@visibleForTesting
List<String> slotKeysFor(DateTime start, DateTime end) {
  final keys = <String>[];
  final startUtc = start.toUtc();
  var slot = DateTime.utc(
    startUtc.year,
    startUtc.month,
    startUtc.day,
    startUtc.hour,
    startUtc.minute < 30 ? 0 : 30,
  );
  final endUtc = end.toUtc();
  while (slot.isBefore(endUtc)) {
    keys.add(slot.toIso8601String().substring(0, 16));
    slot = slot.add(const Duration(minutes: 30));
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
  'isCompleted': booking.isCompleted,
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
