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
typedef ReceiptDocData = Map<String, dynamic>;
typedef ReceiptPayload = Map<String, Object?>;

class FirestoreReceipts {
  const FirestoreReceipts(this._db);

  final FirebaseFirestore _db;

  /// Largest receipt we store, leaving room for the other fields.
  static const maxStoredBytes = 900 * 1000;

  DocumentReference<ReceiptDocData> doc(
    String bookingRef,
    PaymentStage stage,
  ) => _db
      .collection('bookings')
      .doc(bookingRef)
      .collection('receipts')
      .doc(stage.name);

  /// The fields to save for a receipt. Throws [InvalidReceiptException] for
  /// corrupted files or [ReceiptTooLargeException] when it can't fit.
  static Future<ReceiptPayload> prepare(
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

/// Checks that [bytes] is a readable, non-corrupted PDF, PNG, or JPEG receipt.
/// Returns a user-facing error message when invalid, or null when valid.
Future<String?> validateReceiptContent(Uint8List bytes) async {
  if (bytes.isEmpty) {
    return 'This receipt file is empty or corrupted. Please choose another file.';
  }
  final type = _sniffType(bytes);
  if (type == null) {
    return 'This receipt is corrupted or in an unsupported format. '
        'Please upload a valid PDF, PNG, or JPG file.';
  }
  if (type == 'application/pdf') {
    if (!_hasPdfEof(bytes)) {
      return 'This PDF receipt appears to be broken or incomplete. '
          'Please upload a valid PDF or screenshot.';
    }
    return null;
  }
  final hasEndMarker = type == 'image/png'
      ? _hasPngIend(bytes)
      : _hasJpegEoi(bytes);
  if (!hasEndMarker || !await compute(_canDecodeImage, bytes)) {
    return 'This receipt image is broken or corrupted and cannot be opened. '
        'Please upload a valid PNG, JPG, or PDF receipt.';
  }
  return null;
}

/// Validates and shrinks a receipt to fit in a Firestore document.
@visibleForTesting
Future<({Uint8List bytes, String contentType})> shrinkReceipt(
  Uint8List bytes,
) async {
  if (bytes.isEmpty) {
    throw const InvalidReceiptException(
      'This receipt file is empty or corrupted. Please choose another file.',
    );
  }
  final type = _sniffType(bytes);
  if (type == null) {
    throw const InvalidReceiptException(
      'This receipt is corrupted or in an unsupported format. '
      'Please upload a valid PDF, PNG, or JPG file.',
    );
  }
  if (type == 'application/pdf') {
    if (bytes.lengthInBytes > FirestoreReceipts.maxStoredBytes) {
      throw const ReceiptTooLargeException(
        'This PDF receipt is too large (over 900 KB). '
        'Please upload a screenshot or photo of the receipt instead.',
      );
    }
    if (!_hasPdfEof(bytes)) {
      throw const InvalidReceiptException(
        'This PDF receipt appears to be broken or incomplete. '
        'Please upload a valid PDF or screenshot.',
      );
    }
    return (bytes: bytes, contentType: type);
  }

  final hasEndMarker = type == 'image/png'
      ? _hasPngIend(bytes)
      : _hasJpegEoi(bytes);
  if (!hasEndMarker || !await compute(_canDecodeImage, bytes)) {
    throw const InvalidReceiptException(
      'This receipt image is broken or corrupted and cannot be opened. '
      'Please upload a valid PNG, JPG, or PDF receipt.',
    );
  }

  if (bytes.lengthInBytes <= FirestoreReceipts.maxStoredBytes) {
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

bool _canDecodeImage(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    return decoded != null && decoded.width > 0 && decoded.height > 0;
  } catch (_) {
    return false;
  }
}

Uint8List? _shrinkImage(Uint8List bytes) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) return null;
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

bool _hasPdfEof(Uint8List b) {
  const marker = [0x25, 0x25, 0x45, 0x4F, 0x46]; // %%EOF
  final start = b.length > 1024 ? b.length - 1024 : 0;
  for (var i = b.length - marker.length; i >= start; i--) {
    var match = true;
    for (var j = 0; j < marker.length; j++) {
      if (b[i + j] != marker[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

bool _hasPngIend(Uint8List b) {
  const marker = [0x49, 0x45, 0x4E, 0x44]; // IEND
  final start = b.length > 64 ? b.length - 64 : 0;
  for (var i = b.length - marker.length; i >= start; i--) {
    var match = true;
    for (var j = 0; j < marker.length; j++) {
      if (b[i + j] != marker[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

bool _hasJpegEoi(Uint8List b) {
  final start = b.length > 64 ? b.length - 64 : 2;
  for (var i = b.length - 2; i >= start; i--) {
    if (b[i] == 0xFF && b[i + 1] == 0xD9) return true;
  }
  return false;
}
