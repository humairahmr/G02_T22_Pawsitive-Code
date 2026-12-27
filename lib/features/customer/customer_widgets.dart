import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfx/pdfx.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/domain/studio_payment_details.dart';
import 'dart:ui' as ui;

import '../../core/state/firestore_receipts.dart';
import '../../core/domain/validators.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart';
import 'models/my_booking.dart';

const customerRed = Color(0xFFC0392B);
const mutedText = Color(0xFF858585);
const _acceptedReceiptFormats =
    'Accepted payment receipt formats: PDF, PNG and JPG/JPEG.';

typedef CustomerReceiptPdfLoader = Future<PdfDocument> Function(
  Uint8List bytes,
);

void showSoon(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$what will be connected later.')));
}

class SelectedReceiptImage {
  const SelectedReceiptImage({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

Future<bool> _canFlutterDecodeImage(Uint8List bytes) async {
  ui.Codec? codec;
  ui.FrameInfo? frame;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    frame = await codec.getNextFrame();
    return frame.image.width > 0 && frame.image.height > 0;
  } catch (_) {
    return false;
  } finally {
    frame?.image.dispose();
    codec?.dispose();
  }
}

Future<SelectedReceiptImage?> selectReceiptImage(BuildContext context) async {
  try {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (!context.mounted) return null;
    if (file == null) return null;

    final size = await file.length();
    if (!context.mounted) return null;
    if (size == null || size <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selected receipt file is empty or unreadable.'),
        ),
      );
      return null;
    }
    if (size > StudioValidators.maxReceiptBytes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt file must be 5 MB or smaller.')),
      );
      return null;
    }

    final bytes = await file.readAsBytes();
    if (!context.mounted) return null;
    final validation = StudioValidators.validateReceiptBytes(bytes);
    if (!validation.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validation.errorMessage ?? 'Invalid receipt file.'),
        ),
      );
      return null;
    }

    final contentError = await validateReceiptContent(bytes);
    if (!context.mounted) return null;
    if (contentError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(contentError)));
      return null;
    }

    if (validation.detectedType != 'pdf' &&
        !await _canFlutterDecodeImage(bytes)) {
      if (!context.mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This receipt image is broken or corrupted and cannot be displayed. '
            'Please upload a valid PNG, JPG, or PDF receipt.',
          ),
        ),
      );
      return null;
    }

    return SelectedReceiptImage(name: file.name, bytes: bytes);
  } on PlatformException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message == null
                ? 'Could not select the receipt file.'
                : 'Could not select the receipt file: ${error.message}',
          ),
        ),
      );
    }
    return null;
  }
}

Future<String?> _validateReceiptContent(
  Uint8List bytes,
  String? detectedType,
) async {
  debugPrint(
    'Receipt validation: length=${bytes.length}, detectedType=$detectedType',
  );

  final isPdf =
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2D;
  final isJpg =
      bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
  final isPng =
      bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;

  if (!isPdf && !isJpg && !isPng) {
    return 'This file is not a valid JPG, PNG, or PDF receipt.';
  }

  if (isPdf) {
    if (!_hasTrailingBytes(bytes, const [0x25, 0x25, 0x45, 0x4F, 0x46], 2048)) {
      return 'This PDF receipt appears invalid or corrupted. '
          'Please choose a valid PDF or screenshot.';
    }
    try {
      final doc = await PdfDocument.openData(bytes);
      final pages = doc.pagesCount;
      await doc.close();
      if (pages <= 0) {
        return 'This PDF receipt appears empty or corrupted. '
            'Please choose a valid PDF or screenshot.';
      }
    } on MissingPluginException {
      // Allow headless widget tests where pdfx has no platform handler.
    } catch (_) {
      return 'This PDF receipt appears invalid or corrupted. '
          'Please choose a valid PDF or screenshot.';
    }
    return null;
  }

  if (isJpg && !_hasTrailingBytes(bytes, const [0xFF, 0xD9], 64)) {
    return 'This receipt image appears invalid or corrupted. '
        'Please choose a clear JPG, PNG, or PDF.';
  }
  if (isPng && !_hasTrailingBytes(bytes, const [0x49, 0x45, 0x4E, 0x44], 64)) {
    return 'This receipt image appears invalid or corrupted. '
        'Please choose a clear JPG, PNG, or PDF.';
  }

  ui.Codec? codec;
  ui.FrameInfo? frame;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    frame = await codec.getNextFrame();
    if (frame.image.width <= 0 || frame.image.height <= 0) {
      return 'This receipt image appears invalid or corrupted. '
          'Please choose a clear JPG, PNG, or PDF.';
    }
    return null;
  } catch (error) {
    debugPrint('Receipt image decode failed: $error');
    return 'This receipt image appears invalid or corrupted. '
        'Please choose a clear JPG, PNG, or PDF.';
  } finally {
    frame?.image.dispose();
    codec?.dispose();
  }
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

String? detectCustomerReceiptType(
  Uint8List bytes, {
  String? contentType,
  String? fileName,
}) {
  if (bytes.isEmpty || bytes.length > StudioValidators.maxReceiptBytes) {
    return null;
  }

  final signature = StudioValidators.validateReceiptBytes(bytes);
  if (signature.isValid) return signature.detectedType;
  if (_hasPdfSignature(bytes)) return 'pdf';

  final mimeType = contentType?.split(';').first.trim().toLowerCase();
  if (mimeType == 'application/pdf') return 'pdf';
  if (mimeType == 'image/png') return 'png';
  if (mimeType == 'image/jpeg' || mimeType == 'image/jpg') return 'jpg';

  final extension = _receiptExtension(fileName);
  return switch (extension) {
    'pdf' => 'pdf',
    'png' => 'png',
    'jpg' || 'jpeg' => 'jpg',
    _ => null,
  };
}

bool _hasPdfSignature(Uint8List bytes) {
  const marker = [0x25, 0x50, 0x44, 0x46, 0x2D];
  final searchLength = bytes.length < 1024 ? bytes.length : 1024;
  for (var start = 0; start <= searchLength - marker.length; start++) {
    var matches = true;
    for (var offset = 0; offset < marker.length; offset++) {
      if (bytes[start + offset] != marker[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return true;
  }
  return false;
}

String? _receiptExtension(String? source) {
  if (source == null || source.isEmpty) return null;
  final uri = Uri.tryParse(source);
  final name = uri != null && uri.hasScheme
      ? uri.pathSegments.isEmpty
            ? ''
            : uri.pathSegments.last
      : source.split('?').first.split('/').last;
  final dot = name.lastIndexOf('.');
  return dot < 0 ? null : name.substring(dot + 1).toLowerCase();
}

void showCustomerReceiptPreview(
  BuildContext context,
  PaymentReview payment, {
  CustomerReceiptPdfLoader? pdfDocumentLoader,
}) {
  showDialog<void>(
    context: context,
    builder: (_) => _CustomerReceiptPreviewDialog(
      payment: payment,
      pdfDocumentLoader: pdfDocumentLoader ?? PdfDocument.openData,
    ),
  );
}

class _CustomerReceiptPreviewDialog extends StatefulWidget {
  const _CustomerReceiptPreviewDialog({
    required this.payment,
    required this.pdfDocumentLoader,
  });

  final PaymentReview payment;
  final CustomerReceiptPdfLoader pdfDocumentLoader;

  @override
  State<_CustomerReceiptPreviewDialog> createState() =>
      _CustomerReceiptPreviewDialogState();
}

class _CustomerReceiptPreviewDialogState
    extends State<_CustomerReceiptPreviewDialog> {
  late final Future<_CustomerReceiptData> _receiptFuture = _loadReceipt();

  Future<_CustomerReceiptData> _loadReceipt() async {
    final payment = widget.payment;
    final existingBytes = payment.receiptBytes;
    if (existingBytes != null) {
      return _CustomerReceiptData(
        bytes: existingBytes,
        fileName: payment.receiptFileName,
      );
    }

    final storagePath = payment.receiptStoragePath;
    if (storagePath == null || storagePath.isEmpty) {
      throw StateError('Receipt data is unavailable.');
    }

    final storage = FirebaseStorage.instance;
    final reference =
        storagePath.startsWith('https://') ||
            storagePath.startsWith('http://') ||
            storagePath.startsWith('gs://')
        ? storage.refFromURL(storagePath)
        : storage.ref(storagePath);
    final metadata = await reference.getMetadata();
    final bytes = await reference.getData(StudioValidators.maxReceiptBytes);
    if (bytes == null) {
      throw StateError('Receipt data is unavailable.');
    }
    return _CustomerReceiptData(
      bytes: bytes,
      contentType: metadata.contentType,
      fileName: payment.receiptFileName ?? storagePath,
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: DesignTokens.background,
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.payment.receiptFileName ?? 'Receipt',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<_CustomerReceiptData>(
              future: _receiptFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError || snapshot.data == null) {
                  return const _CustomerReceiptPreviewError(
                    message: 'Could not retrieve this receipt. It may be unavailable or you may be offline.',
                  );
                }

                final receipt = snapshot.data!;
                final fileType = detectCustomerReceiptType(
                  receipt.bytes,
                  contentType: receipt.contentType,
                  fileName: receipt.fileName,
                );
                if (fileType == null) {
                  return const _CustomerReceiptPreviewError(
                    message: 'This receipt is corrupted or in an unsupported format.',
                  );
                }
                return _CustomerReceiptRenderer(
                  bytes: receipt.bytes,
                  fileType: fileType,
                  pdfDocumentLoader: widget.pdfDocumentLoader,
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _CustomerReceiptData {
  const _CustomerReceiptData({
    required this.bytes,
    this.contentType,
    this.fileName,
  });

  final Uint8List bytes;
  final String? contentType;
  final String? fileName;
}

class _CustomerReceiptRenderer extends StatefulWidget {
  const _CustomerReceiptRenderer({
    required this.bytes,
    required this.fileType,
    required this.pdfDocumentLoader,
  });

  final Uint8List bytes;
  final String fileType;
  final CustomerReceiptPdfLoader pdfDocumentLoader;

  @override
  State<_CustomerReceiptRenderer> createState() =>
      _CustomerReceiptRendererState();
}

class _CustomerReceiptRendererState extends State<_CustomerReceiptRenderer> {
  PdfController? _pdfController;

  @override
  void initState() {
    super.initState();
    if (widget.fileType == 'pdf') {
      _pdfController = PdfController(
        document: widget.pdfDocumentLoader(widget.bytes),
      );
    }
  }

  @override
  void dispose() {
    _pdfController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pdfController != null) {
      return PdfView(
        controller: _pdfController!,
        builders: PdfViewBuilders<DefaultBuilderOptions>(
          options: const DefaultBuilderOptions(),
          documentLoaderBuilder: (_) =>
              const Center(child: CircularProgressIndicator()),
          errorBuilder: (_, _) => const _CustomerReceiptPreviewError(
            message: 'This PDF receipt is corrupted or could not be opened.',
          ),
        ),
      );
    }

    return InteractiveViewer(
      minScale: .5,
      maxScale: 5,
      child: Center(
        child: Image.memory(
          widget.bytes,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const _CustomerReceiptPreviewError(
            message:
                'This image receipt is corrupted or could not be displayed.',
          ),
        ),
      ),
    );
  }
}

class _CustomerReceiptPreviewError extends StatelessWidget {
  const _CustomerReceiptPreviewError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70),
      ),
    ),
  );
}

class CustomerStatusPill extends StatelessWidget {
  const CustomerStatusPill({
    super.key,
    required this.status,
    this.detailed = false,
    this.completed = false,
  });

  final CustomerStatus status;

  /// true = "Payment rejected" instead of "Rejected".
  final bool detailed;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    late String label;
    late Color bg;
    var fg = Colors.white;
    if (completed) {
      label = 'Completed';
      bg = DesignTokens.confirmedGreen;
    } else {
      switch (status) {
        case CustomerStatus.confirmed:
          label = 'Confirmed';
          bg = DesignTokens.confirmedGreen;
        case CustomerStatus.pendingVerification:
          label = 'Pending verification';
          bg = DesignTokens.studioYellow;
          fg = DesignTokens.cardText;
        case CustomerStatus.paymentDue:
          label = 'Payment due';
          bg = customerRed;
        case CustomerStatus.rejected:
          label = detailed ? 'Payment rejected' : 'Rejected';
          bg = customerRed;
        case CustomerStatus.cancelled:
          label = 'Cancelled';
          bg = const Color(0xFF757575);
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 14),
      ),
    );
  }
}

class PaymentChip extends StatelessWidget {
  const PaymentChip({super.key, required this.status});
  final PaymentStatus status;

  @override
  Widget build(BuildContext context) {
    late String label;
    late Color bg;
    var fg = Colors.white;
    switch (status) {
      case PaymentStatus.unpaid:
        label = 'Payment due';
        bg = customerRed;
      case PaymentStatus.pendingVerification:
        label = 'Pending verification';
        bg = DesignTokens.studioYellow;
        fg = DesignTokens.cardText;
      case PaymentStatus.paid:
        label = 'Paid';
        bg = DesignTokens.confirmedGreen;
      case PaymentStatus.rejected:
        label = 'Rejected';
        bg = const Color(0xFFF8B4AE);
        fg = customerRed;
      case PaymentStatus.cancelled:
        label = 'Cancelled';
        bg = const Color(0xFF757575);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 13),
      ),
    );
  }
}

/// Dark page with a back header, optional stepper, scrolling body and a
/// bottom bar.
class CustomerPage extends StatelessWidget {
  const CustomerPage({
    super.key,
    required this.children,
    this.title,
    this.fallbackLocation = '/customer/home',
    this.header,
    this.stepper,
    this.bottom,
  });

  final String? title;
  final String fallbackLocation;
  final Widget? header;
  final Widget? stepper;
  final List<Widget> children;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  header ??
                      ScreenHeader(
                        title: title ?? '',
                        fallbackLocation: fallbackLocation,
                      ),
                  const SizedBox(height: 12),
                  if (stepper != null) ...[
                    stepper!,
                    const SizedBox(height: 16),
                  ],
                  ...children,
                ],
              ),
            ),
            ?bottom,
          ],
        ),
      ),
    );
  }
}

class CustomerBottomBar extends StatelessWidget {
  const CustomerBottomBar({
    super.key,
    required this.buttonLabel,
    required this.onPressed,
    this.label,
    this.value,
    this.buttonColor,
    this.buttonTextColor,
    this.isLoading = false,
  });

  final String buttonLabel;
  final VoidCallback? onPressed;
  final String? label;
  final String? value;
  final Color? buttonColor;
  final Color? buttonTextColor;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: DesignTokens.background,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (value != null)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label ?? '', style: const TextStyle(color: mutedText)),
                    Text(
                      value!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 28,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    backgroundColor: buttonColor ?? DesignTokens.studioYellow,
                    foregroundColor: buttonTextColor ?? DesignTokens.cardText,
                    disabledBackgroundColor: const Color(0xFFDADADA),
                    disabledForegroundColor: const Color(0xFF8A8A8A),
                  ),
                  child: isLoading
                      ? const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Processing...',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color:
                                        buttonTextColor ??
                                        DesignTokens.cardText,
                                    fontWeight: FontWeight.bold,
                                  ),
                            ),
                          ],
                        )
                      : Text(
                          buttonLabel,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WhiteCard extends StatelessWidget {
  const WhiteCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
      ),
      child: child,
    );
  }
}

class NoteBox extends StatelessWidget {
  const NoteBox({
    super.key,
    required this.text,
    this.color = const Color(0xFFFFF4CC),
    this.textColor = Colors.black87,
    this.icon = Icons.info_outline,
  });

  final String text;
  final Color color;
  final Color textColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: textColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: textColor)),
          ),
        ],
      ),
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.big = false,
  });

  final String label;
  final String value;
  final bool big;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: mutedText, fontSize: big ? 18 : 16),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.bold,
                fontSize: big ? 26 : 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DateBadge extends StatelessWidget {
  const DateBadge({super.key, required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: DesignTokens.studioYellow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            shortMonth(date),
            style: const TextStyle(color: DesignTokens.cardText, fontSize: 16),
          ),
          Text(
            '${date.day}',
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontSize: 28,
              fontWeight: FontWeight.bold,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// 1 Details/Booking · 2 Summary · 3 Payment
class CheckoutStepper extends StatelessWidget {
  const CheckoutStepper({
    super.key,
    required this.current,
    this.firstLabel = 'Details',
  });

  final int current;
  final String firstLabel;

  @override
  Widget build(BuildContext context) {
    final labels = [firstLabel, 'Summary', 'Payment'];
    return Row(
      children: [
        for (var i = 0; i < 3; i++) ...[
          _Step(number: i + 1, label: labels[i], current: current),
          if (i < 2)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: current > i + 1
                    ? DesignTokens.studioYellow
                    : const Color(0xFF48453F),
              ),
            ),
        ],
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.label,
    required this.current,
  });

  final int number;
  final String label;
  final int current;

  @override
  Widget build(BuildContext context) {
    final done = number < current;
    final active = number == current;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done || active
                ? DesignTokens.studioYellow
                : const Color(0xFF48453F),
          ),
          child: done
              ? const Icon(Icons.check, size: 18, color: DesignTokens.cardText)
              : Text(
                  '$number',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: active ? DesignTokens.cardText : Colors.white54,
                  ),
                ),
        ),
        // Only the current step shows its name, so the row fits any width.
        if (active) ...[
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ],
    );
  }
}

class PaymentMethodCards extends StatelessWidget {
  const PaymentMethodCards({
    super.key,
    required this.selected,
    required this.onChanged,
    this.qrSubtitle = 'Scan & Upload receipt',
    this.cashSubtitle = 'Pay within 24 hrs',
  });

  final PaymentMethod selected;
  final ValueChanged<PaymentMethod> onChanged;
  final String qrSubtitle;
  final String cashSubtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _MethodCard(
            icon: Icons.qr_code_2,
            title: 'QR Code',
            subtitle: qrSubtitle,
            selected: selected == PaymentMethod.qrCode,
            onTap: () => onChanged(PaymentMethod.qrCode),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _MethodCard(
            icon: Icons.payments_outlined,
            title: 'Cash',
            subtitle: cashSubtitle,
            selected: selected == PaymentMethod.cash,
            onTap: () => onChanged(PaymentMethod.cash),
          ),
        ),
      ],
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected ? DesignTokens.studioYellow : Colors.transparent,
            width: 3,
          ),
        ),
        child: Column(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: selected
                  ? DesignTokens.studioYellow
                  : const Color(0xFFF0F0F0),
              child: Icon(icon, color: DesignTokens.cardText),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(color: DesignTokens.cardText),
            ),
            Text(subtitle, style: const TextStyle(color: mutedText)),
          ],
        ),
      ),
    );
  }
}

class QrPaymentCard extends StatelessWidget {
  const QrPaymentCard({super.key, required this.reference});
  final String reference;

  void _copy(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied')));
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool copy = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(label, style: const TextStyle(color: mutedText)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (copy)
                  IconButton(
                    tooltip: 'Copy',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _copy(context, value),
                    icon: const Icon(Icons.copy, size: 18, color: mutedText),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      child: Column(
        children: [
          QrImageView(
            data: studioPayment.qrPayload(reference),
            size: 200,
            backgroundColor: Colors.white,
            semanticsLabel: 'Payment QR code for ${studioPayment.payeeLabel}',
          ),
          const Text(
            'Scan with your banking app or e-wallet',
            style: TextStyle(color: mutedText),
          ),
          if (studioPayment.isSample)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Sample payment details for testing',
                style: TextStyle(color: mutedText, fontSize: 12),
              ),
            ),
          const Divider(height: 28, color: Color(0xFFE0E0E0)),
          _row(context, 'Account name', studioPayment.accountName),
          _row(context, 'Bank', studioPayment.bank),
          _row(context, 'Account no.', studioPayment.accountNumber, copy: true),
          _row(context, 'Reference note', reference, copy: true),
        ],
      ),
    );
  }
}

class CashInstructions extends StatelessWidget {
  const CashInstructions({
    super.key,
    required this.amount,
    this.isBalance = false,
    this.dueDate,
  });

  final double amount;
  final bool isBalance;
  final DateTime? dueDate;

  Widget _step(int n, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: DesignTokens.cardText,
          child: Text(
            '$n',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: DesignTokens.cardText, fontSize: 17),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final heading = isBalance
        ? 'Pay full payment at the studio'
        : 'Pay in person within 24 hours';
    final dueLabel = dueDate == null
        ? null
        : '${dayLabel(dueDate!)} ${dueDate!.year}';
    final step1 = isBalance
        ? 'Your booking stays Payment due until full payment is confirmed.'
        : 'Your booking is reserved with the status Payment due.';
    final step2 = isBalance
        ? (dueLabel != null
              ? 'Bring ${formatRm(amount)} to the studio by $dueLabel.'
              : 'Bring ${formatRm(amount)} to the studio at least 1 week before your shoot.')
        : 'Bring ${formatRm(amount)} to the studio within 24 hours.';
    final note = isBalance
        ? (dueLabel != null
              ? 'Please pay by $dueLabel (1 week before your session). The booking is cancelled automatically if unpaid past the due date.'
              : 'Full payment is due 1 week before your session. The booking is cancelled automatically if unpaid past the due date.')
        : 'Please pay within 24 hours. The booking is cancelled automatically if the deposit stays unpaid.';

    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 32,
                backgroundColor: DesignTokens.studioYellow,
                child: Icon(
                  Icons.payments_outlined,
                  color: DesignTokens.cardText,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heading,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: DesignTokens.cardText),
                    ),
                    const Text(
                      'No payment proof required',
                      style: TextStyle(color: mutedText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 28, color: Color(0xFFE0E0E0)),
          _step(1, step1),
          _step(2, step2),
          _step(3, 'Our team marks it as paid once the cash is received.'),
          const SizedBox(height: 10),
          NoteBox(text: note),
        ],
      ),
    );
  }
}

class ReceiptUploadBox extends StatelessWidget {
  const ReceiptUploadBox({
    super.key,
    required this.fileName,
    required this.onPick,
    required this.onRemove,
    this.height = 150,
    this.isLoading = false,
  });

  final String? fileName;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  final double height;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    if (fileName == null) {
      return InkWell(
        onTap: isLoading ? null : onPick,
        borderRadius: BorderRadius.circular(24),
        child: CustomPaint(
          painter: _DashedPainter(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: height,
              minWidth: double.infinity,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isLoading) ...[
                    const SizedBox.square(
                      dimension: 32,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Attaching receipt...',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ] else ...[
                    const Icon(
                      Icons.upload_outlined,
                      color: DesignTokens.studioYellow,
                      size: 40,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tap to upload receipt',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      _acceptedReceiptFormats,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: mutedText),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: DesignTokens.confirmedGreen, width: 2.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFF4A4640),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.photo_camera_outlined,
                  color: Colors.white38,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileName!,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: DesignTokens.cardText),
                    ),
                    const Text(
                      _acceptedReceiptFormats,
                      style: TextStyle(color: mutedText),
                    ),
                  ],
                ),
              ),
              const CircleAvatar(
                radius: 20,
                backgroundColor: DesignTokens.confirmedGreen,
                child: Icon(Icons.check, color: Colors.white),
              ),
            ],
          ),
          Row(
            children: [
              TextButton(
                onPressed: onPick,
                style: TextButton.styleFrom(
                  foregroundColor: DesignTokens.cardText,
                ),
                child: const Text(
                  'Replace',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: onRemove,
                style: TextButton.styleFrom(foregroundColor: customerRed),
                child: const Text(
                  'Remove',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DashedPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF8A857A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(24)),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 8), paint);
        d += 14;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
