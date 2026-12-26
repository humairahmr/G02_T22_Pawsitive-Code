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

class InvalidReceiptException implements Exception {
  const InvalidReceiptException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Validates and makes a receipt fit in a Firestore document.
///
/// * Rejects empty, unrecognized, or corrupted JPG, PNG, and PDF files.
/// * Valid files under 900 KB are kept as they are.
/// * Larger photos are resized to at most 1600 px and saved as JPEG, lowering
///   the quality step by step until they fit.
/// * PDFs can't be shrunk here, so a big one is refused with a clear message.
@visibleForTesting
Future<({Uint8List bytes, String contentType})> shrinkReceipt(
  Uint8List bytes,
) async {
  if (bytes.isEmpty) {
    throw const InvalidReceiptException(
      'This receipt file is empty. Please choose a valid JPG, PNG, or PDF.',
    );
  }
  final type = _sniffType(bytes);
  if (type == null) {
    throw const InvalidReceiptException(
      'This file is not a valid JPG, PNG, or PDF receipt.',
    );
  }
  if (type == 'application/pdf') {
    if (!_hasValidPdfStructure(bytes)) {
      throw const InvalidReceiptException(
        'This PDF receipt appears invalid or corrupted. '
        'Please upload a valid PDF or screenshot instead.',
      );
    }
    if (bytes.lengthInBytes > FirestoreReceipts.maxStoredBytes) {
      throw const ReceiptTooLargeException(
        'This PDF receipt is too large (over 900 KB). '
        'Please upload a screenshot or photo of the receipt instead.',
      );
    }
    return (bytes: bytes, contentType: type);
  }
  if ((type == 'image/jpeg' &&
          !_hasTrailingBytes(bytes, const [0xFF, 0xD9], 64)) ||
      (type == 'image/png' &&
          !_hasTrailingBytes(bytes, const [0x49, 0x45, 0x4E, 0x44], 64))) {
    throw const InvalidReceiptException(
      'This receipt image appears invalid or corrupted. '
      'Please upload a clear JPG or PNG screenshot instead.',
    );
  }
  if (bytes.lengthInBytes <= FirestoreReceipts.maxStoredBytes) {
    final valid = bytes.lengthInBytes < 64 * 1024
        ? _isValidImage(bytes)
        : await compute(_isValidImage, bytes);
    if (!valid) {
      throw const InvalidReceiptException(
        'This receipt image appears invalid or corrupted. '
        'Please upload a clear JPG or PNG screenshot instead.',
      );
    }
    return (bytes: bytes, contentType: type);
  }

  final result = await compute(_shrinkImage, bytes);
  if (result.invalid) {
    throw const InvalidReceiptException(
      'This receipt image appears invalid or corrupted. '
      'Please upload a clear JPG or PNG screenshot instead.',
    );
  }
  final shrunkBytes = result.bytes;
  if (shrunkBytes == null) {
    throw const ReceiptTooLargeException(
      'This receipt image is too large. Please upload a smaller screenshot.',
    );
  }
  return (bytes: shrunkBytes, contentType: 'image/jpeg');
}

bool _isValidImage(Uint8List bytes) {
  try {
    return img.decodeImage(bytes) != null;
  } catch (_) {
    return false;
  }
}

({Uint8List? bytes, bool invalid}) _shrinkImage(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return (bytes: null, invalid: true);
  }
  if (decoded == null) return (bytes: null, invalid: true);
  var image = decoded;
  const maxSide = 1600;
  if (image.width > maxSide || image.height > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide)
        : img.copyResize(image, height: maxSide);
  }
  for (final quality in const [80, 70, 60, 50, 40]) {
    final jpg = img.encodeJpg(image, quality: quality);
    if (jpg.lengthInBytes <= FirestoreReceipts.maxStoredBytes) {
      return (bytes: jpg, invalid: false);
    }
  }
  // Last resort: make it smaller still.
  final smaller = img.copyResize(image, width: image.width ~/ 2);
  final jpg = img.encodeJpg(smaller, quality: 60);
  return jpg.lengthInBytes <= FirestoreReceipts.maxStoredBytes
      ? (bytes: jpg, invalid: false)
      : (bytes: null, invalid: false);
}

bool _hasValidPdfStructure(Uint8List b) {
  if (b.length < 10) return false;
  const header = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
  for (var i = 0; i < header.length; i++) {
    if (b[i] != header[i]) return false;
  }
  const eof = [0x25, 0x25, 0x45, 0x4F, 0x46]; // %%EOF
  final start = b.length > 2048 ? b.length - 2048 : header.length;
  for (var i = b.length - eof.length; i >= start; i--) {
    var match = true;
    for (var j = 0; j < eof.length; j++) {
      if (b[i + j] != eof[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

String? _sniffType(Uint8List b) {
  if (b.length >= 5 &&
      b[0] == 0x25 &&
      b[1] == 0x50 &&
      b[2] == 0x44 &&
      b[3] == 0x46 &&
      b[4] == 0x2D) {
    return 'application/pdf';
  }
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A) {
    return 'image/png';
  }
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  return null;
}

bool _hasTrailingBytes(Uint8List bytes, List<int> marker, int window) {
  if (bytes.length < marker.length) return false;
  final start = bytes.length > window ? bytes.length - window : 0;
  for (var i = bytes.length - marker.length; i >= start; i--) {
    var match = true;
    for (var j = 0; j < marker.length; j++) {
      if (bytes[i + j] != marker[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}
