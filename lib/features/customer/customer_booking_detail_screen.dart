import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_booking.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

void _showReceiptPreview(BuildContext context, PaymentReview payment) {
  final bytes = payment.receiptBytes;
  final previewSize = (MediaQuery.sizeOf(context).width * 0.8)
      .clamp(0.0, 480.0)
      .toDouble();

  showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.black,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    payment.receiptFileName ?? 'Uploaded receipt',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
            if (payment.receiptUploadedAt != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  formatDateTime(payment.receiptUploadedAt!),
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            const SizedBox(height: 12),
            SizedBox.square(
              dimension: previewSize,
              child: InteractiveViewer(
                child: bytes == null
                    ? const _ReceiptUnavailable()
                    : Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const _ReceiptUnavailable(),
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CustomerBookingDetailScreen extends StatelessWidget {
  const CustomerBookingDetailScreen({
    super.key,
    required this.bookingRef,
    this.onReupload,
    this.onSwitchToCash,
    this.onPayBalance,
    this.store,
  });

  final String bookingRef;
  final VoidCallback? onReupload;
  final VoidCallback? onSwitchToCash;
  final VoidCallback? onPayBalance;
  final MyBookingStore? store;

  @override
  Widget build(BuildContext context) {
    final s = store ?? studioRepository.customerBookings;
    return ListenableBuilder(
      listenable: store == null ? studioRepository : s,
      builder: (context, _) {
        final mine = s.byRef(bookingRef);
        final admin = s.paymentsOf(bookingRef);
        if (mine == null || admin == null) {
          return const Scaffold(
            backgroundColor: DesignTokens.background,
            body: Center(child: Text('Booking not found')),
          );
        }
        final status = customerStatus(admin);
        final pay = customerPayment(admin);
        final full = admin.isConfirmed;

        return CustomerPage(
          title: 'Booking details',
          fallbackLocation: '/customer/profile',
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Booking ref',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Text(
                        admin.ref,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                CustomerStatusPill(status: status, detailed: true),
              ],
            ),
            const SizedBox(height: 16),
            if (pay.status == PaymentStatus.rejected) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF2B1B1B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: customerRed, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.error_outline, color: Color(0xFFE57C73)),
                        SizedBox(width: 10),
                        Text(
                          'Note from the studio',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '“${pay.rejectionNote ?? 'Please contact the studio.'}”',
                      style: const TextStyle(
                        color: Color(0xFFE57C73),
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            _SessionCard(mine: mine, packageName: admin.packageName),
            const SizedBox(height: 16),
            if (full)
              WhiteCard(
                padding: EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      size: 60,
                      color: Color(0xFF8A8A8A),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'You’ve completed your full payment',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: mutedText, fontSize: 19),
                    ),
                    if (admin.deposit.receiptUploadedAt != null) ...[
                      const SizedBox(height: 16),
                      _ReceiptLink(
                        payment: admin.deposit,
                        label: 'View uploaded receipt',
                      ),
                    ],
                    if (admin.balance.receiptUploadedAt != null) ...[
                      const SizedBox(height: 8),
                      _ReceiptLink(
                        payment: admin.balance,
                        label: 'View balance receipt',
                      ),
                    ],
                  ],
                ),
              )
            else
              _PaymentCard(admin: admin),
            const SizedBox(height: 16),
            ..._actions(admin, pay),
            Center(
              child: TextButton.icon(
                onPressed: () => showSoon(context, 'Contacting the studio'),
                style: TextButton.styleFrom(
                  foregroundColor: DesignTokens.studioYellow,
                ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text(
                  'Contact studio',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _actions(AdminBooking admin, PaymentReview pay) {
    Widget yellow(String label, VoidCallback? onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 56,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: DesignTokens.studioYellow,
            foregroundColor: DesignTokens.cardText,
          ),
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
        ),
      ),
    );
    Widget outlined(String label, VoidCallback? onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 56,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white, width: 1.5),
          ),
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
        ),
      ),
    );

    if (pay.status == PaymentStatus.rejected) {
      return pay.method == PaymentMethod.qrCode
          ? [
              yellow('Re-upload receipt', onReupload),
              outlined('Switch to cash payment', onSwitchToCash),
            ]
          : [yellow('Pay with QR code instead', onReupload)];
    }
    if (admin.deposit.status == PaymentStatus.paid &&
        admin.balance.status == PaymentStatus.unpaid) {
      return [yellow('Pay balance', onPayBalance)];
    }
    return const [];
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.mine, required this.packageName});

  final MyBooking mine;
  final String packageName;

  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DateBadge(date: mine.when),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      packageName,
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.w900,
                        fontSize: 24,
                      ),
                    ),
                    Text(
                      '${weekdayShort(mine.when)} · ${timeLabel(mine.when)} · ${mine.location}',
                      style: const TextStyle(color: mutedText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 28, color: Color(0xFFE0E0E0)),
          // TODO: replace with a real map
          Container(
            height: 130,
            decoration: BoxDecoration(
              color: const Color(0xFFE2E0D8),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Center(
              child: Icon(
                Icons.location_on_outlined,
                size: 48,
                color: DesignTokens.cardText,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${mine.location} · Outdoor shoot',
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          const Text(
            'Exact spot is confirmed by the studio 1 day before.',
            style: TextStyle(color: mutedText),
          ),
        ],
      ),
    );
  }
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.admin});
  final AdminBooking admin;

  @override
  Widget build(BuildContext context) {
    final d = admin.deposit;
    final b = admin.balance;
    final depositPaid = d.status == PaymentStatus.paid;

    return WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment',
            style: TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.w900,
              fontSize: 28,
            ),
          ),
          const SizedBox(height: 10),
          _PayRow(
            title: 'Deposit',
            payment: d,
            subtitle: depositPaid ? 'Paid' : 'Pay within 24 hours of booking',
          ),
          if (d.method == PaymentMethod.qrCode && d.receiptUploadedAt != null)
            _ReceiptLink(
              payment: d,
              label: 'View uploaded receipt',
              rejected: d.status == PaymentStatus.rejected,
            ),
          if (d.status == PaymentStatus.rejected &&
              d.method == PaymentMethod.qrCode)
            const NoteBox(text: 'Re-upload your receipt in 24 hours.')
          else if (d.status == PaymentStatus.unpaid &&
              d.method == PaymentMethod.cash)
            NoteBox(text: 'Bring ${formatRm(d.amount)} on your session day.'),
          const Divider(height: 28, color: Color(0xFFE0E0E0)),
          _PayRow(
            title: 'Balance',
            payment: b,
            subtitle: 'Due ${admin.balanceDue} · 1 week before your shoot',
            locked: !depositPaid,
          ),
          if (b.method == PaymentMethod.qrCode && b.receiptUploadedAt != null)
            _ReceiptLink(
              payment: b,
              label: 'View balance receipt',
              rejected: b.status == PaymentStatus.rejected,
            ),
          if (depositPaid &&
              b.status == PaymentStatus.rejected &&
              b.method == PaymentMethod.qrCode)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: NoteBox(text: 'Re-upload your receipt in 24 hours.'),
            )
          else if (depositPaid &&
              b.status == PaymentStatus.unpaid &&
              b.method == PaymentMethod.cash)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: NoteBox(
                text: 'Bring ${formatRm(b.amount)} on your session day.',
              ),
            ),
        ],
      ),
    );
  }
}

class _ReceiptLink extends StatelessWidget {
  const _ReceiptLink({
    required this.payment,
    required this.label,
    this.rejected = false,
  });

  final PaymentReview payment;
  final String label;
  final bool rejected;

  @override
  Widget build(BuildContext context) {
    final color = rejected ? customerRed : mutedText;
    return InkWell(
      onTap: () => _showReceiptPreview(context, payment),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(Icons.visibility_outlined, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: TextStyle(color: color)),
            ),
            const Icon(Icons.chevron_right, color: mutedText),
          ],
        ),
      ),
    );
  }
}

class _ReceiptUnavailable extends StatelessWidget {
  const _ReceiptUnavailable();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF4A4640),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.photo_camera_outlined, color: Colors.white54, size: 48),
          SizedBox(height: 12),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'No receipt image is stored for this payment.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}

class _PayRow extends StatelessWidget {
  const _PayRow({
    required this.title,
    required this.payment,
    required this.subtitle,
    this.locked = false,
  });

  final String title;
  final PaymentReview payment;
  final String subtitle;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final rejected = !locked && payment.status == PaymentStatus.rejected;
    final color = locked
        ? mutedText
        : rejected
        ? customerRed
        : DesignTokens.cardText;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 22,
                ),
              ),
              Text(subtitle, style: const TextStyle(color: mutedText)),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatRm(payment.amount),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 22,
              ),
            ),
            const SizedBox(height: 4),
            if (locked)
              const Text('Locked', style: TextStyle(color: mutedText))
            else
              PaymentChip(status: payment.status),
          ],
        ),
      ],
    );
  }
}
