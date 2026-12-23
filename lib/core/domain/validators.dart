import 'dart:typed_data';

class ValidationException implements Exception {
  const ValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ReceiptValidationResult {
  const ReceiptValidationResult._({
    required this.isValid,
    this.detectedType,
    this.errorMessage,
  });

  const ReceiptValidationResult.valid(String type)
    : this._(isValid: true, detectedType: type);

  const ReceiptValidationResult.invalid(String message)
    : this._(isValid: false, errorMessage: message);

  final bool isValid;
  final String? detectedType;
  final String? errorMessage;
}

abstract final class StudioValidators {
  static const int maxReceiptBytes = 5 * 1024 * 1024; // 5 MB

  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
  );

  static final RegExp _myPhoneRegex = RegExp(r'^\+60[1-9][0-9]{7,9}$');

  /// Normalizes a Malaysian phone number to `+60...` format.
  /// Throws [ValidationException] if invalid.
  static String normalizeMalaysianPhone(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\s\-()]'), '').trim();
    if (cleaned.isEmpty) {
      throw const ValidationException('Enter your phone number.');
    }
    String normalized;
    if (cleaned.startsWith('+60')) {
      normalized = cleaned;
    } else if (cleaned.startsWith('60')) {
      normalized = '+$cleaned';
    } else if (cleaned.startsWith('0')) {
      normalized = '+60${cleaned.substring(1)}';
    } else {
      throw const ValidationException(
        'Use a valid Malaysian phone number (e.g. +60123456789 or 0123456789).',
      );
    }

    if (!_myPhoneRegex.hasMatch(normalized)) {
      throw const ValidationException(
        'Use a valid Malaysian phone number (e.g. +60123456789).',
      );
    }
    return normalized;
  }

  static String? validatePhone(String? raw) {
    try {
      normalizeMalaysianPhone(raw ?? '');
      return null;
    } on ValidationException catch (e) {
      return e.message;
    }
  }

  static String? validateEmail(String? raw) {
    final email = (raw ?? '').trim();
    if (email.isEmpty) return 'Enter your email address.';
    if (!_emailRegex.hasMatch(email)) return 'Enter a valid email address.';
    return null;
  }

  static String? validateName(String? raw) {
    final name = (raw ?? '').trim();
    if (name.isEmpty) return 'Enter your name.';
    if (name.length < 2) return 'Name must be at least 2 characters.';
    return null;
  }

  static String? validatePrice(String? raw, {double? mustBeLessThan}) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return 'Enter a price.';
    final value = double.tryParse(text);
    if (value == null || value.isNaN || value.isInfinite) {
      return 'Enter numbers only.';
    }
    if (value <= 0) return 'Price must be greater than RM 0.';
    if (mustBeLessThan != null && value >= mustBeLessThan) {
      return 'Offer price must be lower than the normal price.';
    }
    return null;
  }

  static String? validateDiscount(String? raw, {required bool isPercent}) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) {
      return isPercent ? 'Enter a discount percentage.' : 'Enter a discount.';
    }
    final value = double.tryParse(text);
    if (value == null || value.isNaN || value.isInfinite) {
      return 'Enter numbers only.';
    }
    if (value <= 0) {
      return isPercent
          ? 'Discount must be greater than 0%.'
          : 'Discount must be greater than RM 0.';
    }
    if (isPercent && value > 100) {
      return 'Percentage discount cannot exceed 100%.';
    }
    return null;
  }

  static String? validateOfferWindow(
    DateTime launches,
    DateTime closes, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final todayStart = DateTime(current.year, current.month, current.day);
    if (launches.isBefore(todayStart)) {
      return 'Launch date cannot be in the past.';
    }
    if (!closes.isAfter(launches)) {
      return 'Close date and time must be after launch.';
    }
    return null;
  }

  static const int minBookingLeadDays = 7;

  static const String bookingLeadTimeMessage =
      'Full payment needs to be made a week before the actual date. '
      'Sorry for the inconvenience.';

  static DateTime earliestBookingDate({DateTime? now}) {
    final current = now ?? DateTime.now();
    return DateTime(
      current.year,
      current.month,
      current.day + minBookingLeadDays,
    );
  }

  static bool isBookingDateTooSoon(DateTime date, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final todayStart = DateTime(current.year, current.month, current.day);
    final selectedDay = DateTime(date.year, date.month, date.day);
    return !selectedDay.isBefore(todayStart) &&
        selectedDay.isBefore(earliestBookingDate(now: current));
  }

  static String? validateBookingDate(DateTime date, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final todayStart = DateTime(current.year, current.month, current.day);
    final selectedDay = DateTime(date.year, date.month, date.day);
    if (selectedDay.isBefore(todayStart)) {
      return 'Please choose today or a future date.';
    }
    if (selectedDay.isBefore(earliestBookingDate(now: current))) {
      return bookingLeadTimeMessage;
    }
    return null;
  }

  /// Validates receipt bytes by magic header (JPG, PNG, PDF) and max size (5 MB).
  /// Never trusts the filename or extension alone.
  static ReceiptValidationResult validateReceiptBytes(Uint8List bytes) {
    if (bytes.isEmpty) {
      return const ReceiptValidationResult.invalid(
        'The selected file is empty.',
      );
    }
    if (bytes.length > maxReceiptBytes) {
      return const ReceiptValidationResult.invalid(
        'Receipt file must be 5 MB or smaller.',
      );
    }

    // JPG: FF D8 FF
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return const ReceiptValidationResult.valid('jpg');
    }

    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return const ReceiptValidationResult.valid('png');
    }

    // PDF: %PDF- (25 50 44 46 2D)
    if (bytes.length >= 5 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2D) {
      return const ReceiptValidationResult.valid('pdf');
    }

    return const ReceiptValidationResult.invalid(
      'Accepted payment receipt formats: PDF, PNG and JPG/JPEG.',
    );
  }
}
