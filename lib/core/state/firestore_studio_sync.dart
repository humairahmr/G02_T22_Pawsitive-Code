import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../../features/admin/models/admin_booking.dart';
import '../../features/admin/models/payment_review.dart';

/// Bridges [StudioRepository] with Cloud Firestore real-time streams and
/// Cloud Storage receipt uploads when Firebase is initialized.
class FirestoreStudioSync {
  FirestoreStudioSync._();

  static final FirestoreStudioSync instance = FirestoreStudioSync._();

  final List<StreamSubscription<Object?>> _subs = [];

  bool get isAvailable => Firebase.apps.isNotEmpty;

  static String receiptStoragePath({
    required String customerUid,
    required String bookingRef,
    required PaymentStage stage,
    required String extension,
  }) => 'receipts/$customerUid/$bookingRef/${stage.name}.$extension';

  /// Uploads validated receipt bytes to Cloud Storage and returns its path.
  Future<String?> uploadReceipt({
    required String customerUid,
    required String bookingRef,
    required PaymentStage stage,
    required Uint8List bytes,
    required String extension,
  }) async {
    if (!isAvailable) return null;
    final path = receiptStoragePath(
      customerUid: customerUid,
      bookingRef: bookingRef,
      stage: stage,
      extension: extension,
    );
    final ref = FirebaseStorage.instance.ref(path);
    final contentType = switch (extension.toLowerCase()) {
      'png' => 'image/png',
      'pdf' => 'application/pdf',
      _ => 'image/jpeg',
    };
    await ref.putData(bytes, SettableMetadata(contentType: contentType));
    return path;
  }

  /// Creates a booking atomically inside a Firestore transaction to prevent
  /// double-booking across concurrent customer devices.
  Future<void> createBookingTransaction({
    required AdminBooking booking,
    required DateTime shootStartUtc,
    required DateTime shootEndUtc,
    required String customerUid,
  }) async {
    if (!isAvailable) return;
    final db = FirebaseFirestore.instance;
    final bookingDoc = db.collection('bookings').doc(booking.ref);
    final slotKey = shootStartUtc.toIso8601String().substring(0, 13);
    final slotLockDoc = db.collection('slotLocks').doc(slotKey);

    await db.runTransaction((tx) async {
      final lockSnap = await tx.get(slotLockDoc);
      if (lockSnap.exists && lockSnap.data()?['active'] == true) {
        throw StateError('That time was just taken.');
      }
      tx.set(slotLockDoc, {
        'active': true,
        'bookingRef': booking.ref,
        'startUtc': Timestamp.fromDate(shootStartUtc),
        'endUtc': Timestamp.fromDate(shootEndUtc),
      });
      tx.set(bookingDoc, {
        'ref': booking.ref,
        'customerUid': customerUid,
        'customerName': booking.customerName,
        'packageName': booking.packageName,
        'total': booking.total,
        'dateLabel': booking.dateLabel,
        'sortKey': booking.sortKey,
        'dueKey': booking.dueKey,
        'balanceDue': booking.balanceDue,
        'requiresFullPayment': booking.requiresFullPayment,
        'deposit': {
          'status': booking.deposit.status.name,
          'method': booking.deposit.method.name,
          'amount': booking.deposit.amount,
          'receiptStoragePath': booking.deposit.receiptStoragePath,
        },
        'balance': {
          'status': booking.balance.status.name,
          'method': booking.balance.method.name,
          'amount': booking.balance.amount,
        },
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.set(bookingDoc.collection('paymentHistory').doc(), {
        'timestamp': FieldValue.serverTimestamp(),
        'actor': booking.customerName,
        'action': 'Booking requested',
        'toStatus': booking.deposit.status.name,
      });
    });
  }

  /// Appends a status change to Firestore + its append-only `paymentHistory`.
  Future<void> recordStatusTransition({
    required String bookingRef,
    required PaymentStage stage,
    required PaymentStatus nextStatus,
    required String actor,
    String? note,
  }) async {
    if (!isAvailable) return;
    final db = FirebaseFirestore.instance;
    final doc = db.collection('bookings').doc(bookingRef);
    await db.runTransaction((tx) async {
      tx.update(doc, {
        '${stage.name}.status': nextStatus.name,
        '${stage.name}.rejectionNote': ?note,
      });
      tx.set(doc.collection('paymentHistory').doc(), {
        'timestamp': FieldValue.serverTimestamp(),
        'actor': actor,
        'action': '${stage.name} -> ${nextStatus.name}',
        'toStatus': nextStatus.name,
        'note': ?note,
      });
    });
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }
}
