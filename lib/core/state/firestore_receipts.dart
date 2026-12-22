import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../features/admin/models/payment_review.dart';

/// Payment receipts stored in Firestore, one document per payment stage:
///
/// ```
/// bookings/{ref}/receipts/{deposit|balance}
///     data (bytes), fileName, contentType, uploadedAt
/// ```
///
/// The project is on the free Spark plan, which has no Cloud Storage, so
/// receipts live in Firestore instead. A Firestore document holds at most
/// 1 MB, so photos are shrunk first (a receipt stays readable at 1600 px).
class FirestoreReceipts {
  const FirestoreReceipts(this._db);

  final FirebaseFirestore _db;

  /// Largest receipt we store, leaving room for the other fields.
  static const maxStoredBytes = 900 * 1000;

  DocumentReference<Map<String, dynamic>> doc(
    String bookingRef,
    PaymentStage stage,
  ) => _db
      .collection('bookings')
      .doc(bookingRef)
      .collection('receipts')
      .doc(stage.name);

  /// The fields to save for a receipt. Throws [ReceiptTooLargeException] when
  /// it can't be made small enough (for example, a very large PDF).
  static Future<Map<String, Object?>> prepare(
    Uint8List bytes,
    String? fileName,
  ) async {
    final shrunk = await shrinkReceipt(bytes);
    return {
      'data': Blob(shrunk.bytes),
      'fileName': fileName,
      'contentType': shrunk.contentType,
      'uploadedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Downloads a receipt, or null when there isn't one.
  Future<StoredReceipt?> load(String bookingRef, PaymentStage stage) async {
    final snap = await doc(bookingRef, stage).get();
    final data = snap.data();
    final blob = data?['data'];
    if (blob is! Blob) return null;
    return StoredReceipt(
      bytes: blob.bytes,
      fileName: data?['fileName'] as String?,
      contentType: data?['contentType'] as String?,
    );
  }
}

@immutable
class StoredReceipt {
  const StoredReceipt({required this.bytes, this.fileName, this.contentType});
  final Uint8List bytes;
  final String? fileName;
  final String? contentType;
}

class ReceiptTooLargeException implements Exception {
  const ReceiptTooLargeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Makes a receipt fit in a Firestore document.
///
/// * Small files are kept as they are.
/// * Photos are resized to at most 1600 px and saved as JPEG, lowering the
///   quality step by step until they fit.
/// * PDFs can't be shrunk here, so a big one is refused with a clear message.
@visibleForTesting
Future<({Uint8List bytes, String contentType})> shrinkReceipt(
  Uint8List bytes,
) async {
  final type = _sniffType(bytes);
  if (bytes.lengthInBytes <= FirestoreReceipts.maxStoredBytes) {
    return (bytes: bytes, contentType: type);
  }
  if (type == 'application/pdf') {
    throw const ReceiptTooLargeException(
      'This PDF receipt is too large (over 900 KB). '
      'Please upload a screenshot or photo of the receipt instead.',
    );
  }
  final result = await compute(_shrinkImage, bytes);
  if (result == null) {
    throw const ReceiptTooLargeException(
      'This receipt image is too large. Please upload a smaller screenshot.',
    );
  }
  return (bytes: result, contentType: 'image/jpeg');
}

Uint8List? _shrinkImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var image = decoded;
  const maxSide = 1600;
  if (image.width > maxSide || image.height > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide)
        : img.copyResize(image, height: maxSide);
  }
  for (final quality in const [80, 70, 60, 50, 40]) {
    final jpg = img.encodeJpg(image, quality: quality);
    if (jpg.lengthInBytes <= FirestoreReceipts.maxStoredBytes) return jpg;
  }
  // Last resort: make it smaller still.
  final smaller = img.copyResize(image, width: image.width ~/ 2);
  final jpg = img.encodeJpg(smaller, quality: 60);
  return jpg.lengthInBytes <= FirestoreReceipts.maxStoredBytes ? jpg : null;
}

String _sniffType(Uint8List b) {
  if (b.length >= 4 &&
      b[0] == 0x25 &&
      b[1] == 0x50 &&
      b[2] == 0x44 &&
      b[3] == 0x46) {
    return 'application/pdf';
  }
  if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
  return 'image/jpeg';
}
