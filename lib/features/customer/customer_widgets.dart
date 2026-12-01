import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart';
import 'models/my_booking.dart';

const customerRed = Color(0xFFC0392B);
const mutedText = Color(0xFF858585);

void showSoon(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$what will be connected later.')));
}

class SelectedReceiptImage {
  const SelectedReceiptImage({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

Future<SelectedReceiptImage?> selectReceiptImage(BuildContext context) async {
  try {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png'],
    );
    if (!context.mounted) return null;
    if (file == null) return null;

    final size = await file.length();
    if (!context.mounted) return null;
    if (size == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not read the selected receipt.')),
      );
      return null;
    }
    if (size > 5 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt image must be 5 MB or smaller.')),
      );
      return null;
    }

    final bytes = await file.readAsBytes();
    if (!context.mounted) return null;
    if (bytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not read the selected receipt.')),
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
                ? 'Could not select the receipt image.'
                : 'Could not select the receipt image: ${error.message}',
          ),
        ),
      );
    }
    return null;
  }
}

class CustomerStatusPill extends StatelessWidget {
  const CustomerStatusPill({
    super.key,
    required this.status,
    this.detailed = false,
  });

  final CustomerStatus status;

  /// true = "Payment rejected" instead of "Rejected".
  final bool detailed;

  @override
  Widget build(BuildContext context) {
    late String label;
    late Color bg;
    var fg = Colors.white;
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
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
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
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Processing...',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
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
          Text(
            label,
            style: TextStyle(color: mutedText, fontSize: big ? 18 : 16),
          ),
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
  });

  final PaymentMethod selected;
  final ValueChanged<PaymentMethod> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _MethodCard(
            icon: Icons.qr_code_2,
            title: 'QR Code',
            subtitle: 'Scan & Upload receipt',
            selected: selected == PaymentMethod.qrCode,
            onTap: () => onChanged(PaymentMethod.qrCode),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _MethodCard(
            icon: Icons.payments_outlined,
            title: 'Cash',
            subtitle: 'Pay on arrival',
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
              style: const TextStyle(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.w900,
                fontSize: 22,
              ),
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
            child: Text(label, style: const TextStyle(color: mutedText)),
          ),
          Text(
            value,
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
              fontSize: 16,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      child: Column(
        children: [
          // TODO: replace with the studio's real QR image (Assets/Image/...)
          const Icon(Icons.qr_code_2, size: 200, color: Colors.black),
          const Text(
            'Scan with your banking app or e-wallet',
            style: TextStyle(color: mutedText),
          ),
          const Divider(height: 28, color: Color(0xFFE0E0E0)),
          _row(context, 'Account name', 'Blackbox Studio'),
          _row(context, 'Bank', 'Maybank'),
          _row(context, 'Account no.', '5123 4567 8901', copy: true),
          _row(context, 'Reference note', reference, copy: true),
        ],
      ),
    );
  }
}

class CashInstructions extends StatelessWidget {
  const CashInstructions({super.key, required this.amount});
  final double amount;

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
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pay in person on arrival',
                      style: TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.w900,
                        fontSize: 21,
                      ),
                    ),
                    Text(
                      'No payment proof required',
                      style: TextStyle(color: mutedText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 28, color: Color(0xFFE0E0E0)),
          _step(1, 'Your booking is reserved with the status Payment due.'),
          _step(2, 'Bring ${formatRm(amount)} on your session day.'),
          _step(3, 'Our team marks it as paid once the cash is received.'),
          const SizedBox(height: 10),
          const NoteBox(
            text:
                'Please pay in 24 hours. The booking is cancelled '
                'automatically if the deposit stays unpaid.',
          ),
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
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Column(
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
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
                Text(
                  'JPG or PNG · max 5 MB',
                  style: TextStyle(color: mutedText),
                ),
                ],
              ],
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
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.bold,
                        fontSize: 19,
                      ),
                    ),
                    const Text(
                      '1.2 MB · JPG',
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
