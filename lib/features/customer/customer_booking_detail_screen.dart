import '../booking_amendment.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_booking.dart';
import '../admin/models/payment_review.dart';
import 'booking_feedback.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';
import 'shoot.dart';
import 'customer_rejected_booking_details.dart';

class CustomerBookingDetailScreen extends StatelessWidget {
  const CustomerBookingDetailScreen({
    super.key,
    required this.bookingRef,
    this.store,
    this.firestore,
    this.onReupload,
    this.onSwitchToCash,
    this.onPayBalance,
    this.onCancel,
    this.onContactStudio,
    this.receiptPdfDocumentLoader,
  });

  final String bookingRef;
  final MyBookingStore? store;
  final FirebaseFirestore? firestore;
  final VoidCallback? onReupload;
  final VoidCallback? onSwitchToCash;
  final VoidCallback? onPayBalance;
  final VoidCallback? onCancel;
  final VoidCallback? onContactStudio;
  final CustomerReceiptPdfLoader? receiptPdfDocumentLoader;

  MyBookingStore get _store => store ?? studioRepository.customerBookings;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  bool _hasReceipt(PaymentReview payment) =>
      payment.receiptBytes != null ||
      payment.receiptStoragePath != null ||
      payment.receiptFileName != null;

  String _dateTimeLabel(DateTime dt) =>
      '${dayLabel(dt)} ${dt.year}, ${timeLabel(dt)}';

  String? _depositDueText(AdminBooking admin) {
    if (admin.deposit.status == PaymentStatus.paid ||
        admin.deposit.status == PaymentStatus.cancelled) {
      return null;
    }
    if (admin.deposit.method == PaymentMethod.cash &&
        admin.deposit.status == PaymentStatus.unpaid) {
      final due = admin.depositCashDueAt;
      return due == null
          ? 'Due 24 hours after booking'
          : 'Due ${_dateTimeLabel(due)} · 24 hours after booking';
    }
    return null;
  }

  String? _balanceDueText(AdminBooking admin) {
    if (admin.requiresFullPayment ||
        admin.balance.status == PaymentStatus.paid ||
        admin.balance.status == PaymentStatus.cancelled) {
      return null;
    }
    final due = admin.balanceDueAt;
    if (due == null) return 'Due 1 week before your shoot';
    return 'Due ${dayLabel(due)} ${due.year} · 1 week before your shoot';
  }

  static String _cancelledText(PaymentReview payment) {
    const released =
        'This booking has been cancelled and the date has been released.';
    final note = payment.rejectionNote?.trim() ?? '';
    if (note.isEmpty || note == 'Cancelled by customer') return released;
    return 'The studio cancelled this booking. Reason: "$note"';
  }

  Future<void> _confirmAndCancel(
    BuildContext context,
    MyBookingStore bookings,
    MyBooking mine,
    AdminBooking admin,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel booking?'),
        content: const Text(
          'Your booking will be marked as cancelled and the time slot will be released immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep booking'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: customerRed),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final latest = bookings.paymentsOf(mine.ref);
    if (latest == null ||
        latest.releasesSlot ||
        latest.isCompleted ||
        latest.isConfirmed ||
        latest.current.stage != admin.current.stage ||
        latest.current.status != admin.current.status) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Booking changed. Check the latest status.'),
        ),
      );
      return;
    }
    if (onCancel != null) {
      onCancel!();
      return;
    }
    if (store == null) {
      studioRepository.cancelBooking(
        mine.ref,
        actor: admin.customerName,
        note: 'Cancelled by customer',
      );
      return;
    }
    final target = latest.current;
    bookings.payments.replaceBooking(
      latest.withPayment(
        target.copyWith(
          status: PaymentStatus.cancelled,
          rejectionNote: 'Cancelled by customer',
        ),
        historyEntry: BookingHistoryEntry(
          timestamp: DateTime.now(),
          actor: admin.customerName,
          action: 'Booking cancelled',
          fromStatus: target.status,
          toStatus: PaymentStatus.cancelled,
          note: 'Cancelled by customer',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bookings = _store;
    return ListenableBuilder(
      listenable: store == null ? studioRepository : bookings,
      builder: (context, _) {
        final mine = bookings.byRef(bookingRef);
        final admin = bookings.paymentsOf(bookingRef);
        if (mine == null || admin == null) {
          return const Scaffold(
            backgroundColor: DesignTokens.background,
            body: Center(child: Text('Booking not found')),
          );
        }

        final status = customerStatus(admin);
        final payment = customerPayment(admin);
        final stageQuery = payment.stage == PaymentStage.balance
            ? '?stage=balance'
            : '';
        if (status == CustomerStatus.rejected) {
          return RejectedBookingDetails(
            booking: admin,
            mine: mine,
            onReupload:
                onReupload ??
                () => context.push(
                  '/customer/bookings/${mine.ref}/reupload$stageQuery',
                ),
            onSwitchToCash:
                onSwitchToCash ??
                () => context.push(
                  '/customer/bookings/${mine.ref}/cash$stageQuery',
                ),
            onCancel: () => _confirmAndCancel(context, bookings, mine, admin),
            receiptPdfDocumentLoader: receiptPdfDocumentLoader,
          );
        }
        final depositDueText = _depositDueText(admin);
        final balanceDueText = _balanceDueText(admin);
        final balanceDueAt = admin.balanceDueAt;
        final isCancelled = status == CustomerStatus.cancelled;
        final isRejected = status == CustomerStatus.rejected;
        final isConfirmed = status == CustomerStatus.confirmed;
        final isPending = status == CustomerStatus.pendingVerification;
        final isCashUnpaid =
            admin.deposit.method == PaymentMethod.cash &&
            admin.deposit.status == PaymentStatus.unpaid &&
            status == CustomerStatus.paymentDue;
        final isQrUnpaid =
            !isCancelled &&
            !isConfirmed &&
            payment.method == PaymentMethod.qrCode &&
            payment.status == PaymentStatus.unpaid;

        return CustomerPage(
          title: 'Booking details',
          fallbackLocation: '/customer/home',
          children: [
            // Header: Booking ref + status pill
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Booking ref',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        mine.ref,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                if (status != CustomerStatus.paymentDue)
                  Flexible(
                    child: CustomerStatusPill(
                      status: status,
                      completed: admin.isCompleted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            if (isRejected) ...[
              const SizedBox(height: 10),
              const _InlineInfoBanner(
                text: 'Reupload your receipt in 24 hours',
              ),
            ],

            // Summary card with yellow date badge + map preview
            WhiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: DesignTokens.studioYellow,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _months[mine.when.month - 1],
                              style: const TextStyle(
                                color: DesignTokens.cardText,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${mine.when.day}',
                              style: const TextStyle(
                                color: DesignTokens.cardText,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              customerPackageTitle(admin.packageName),
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(color: DesignTokens.cardText),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_weekdays[mine.when.weekday - 1]} · ${timeLabel(mine.when)}',
                              style: const TextStyle(
                                color: mutedText,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    height: 110,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAE8E1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.location_on_outlined,
                        size: 36,
                        color: DesignTokens.cardText,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    mine.location.trim().isNotEmpty
                        ? mine.location
                        : 'Studio location',
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Exact spot is confirmed by the studio 1 day before.',
                    style: TextStyle(color: mutedText, fontSize: 12),
                  ),
                  if (mine.note != null && mine.note!.isNotEmpty) ...[
                    const Divider(height: 20, color: Color(0xFFE0E0E0)),
                    KeyValueRow(label: 'Special request', value: mine.note!),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),

            BookingAmendment(bookingRef),
            // Payment card
            WhiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isConfirmed) ...[
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: admin.requiresFullPayment ? 16 : 28,
                      ),
                      child: const Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 64,
                              color: Color(0xFF9E9E9E),
                            ),
                            SizedBox(height: 14),
                            Text(
                              "You've completed your full payment",
                              textAlign: TextAlign.center,
                              style: TextStyle(color: mutedText, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (admin.requiresFullPayment &&
                        payment.method == PaymentMethod.qrCode) ...[
                      KeyValueRow(label: 'Method', value: payment.methodLabel),
                      const SizedBox(height: 6),
                      PaymentChip(status: payment.status),
                      if (_hasReceipt(payment)) ...[
                        const SizedBox(height: 6),
                        _ReceiptRow(
                          label: 'View uploaded receipt',
                          tint: mutedText,
                          onTap: () => showCustomerReceiptPreview(
                            context,
                            payment,
                            pdfDocumentLoader: receiptPdfDocumentLoader,
                          ),
                        ),
                      ],
                    ],
                  ] else ...[
                    Text(
                      'Payment',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: DesignTokens.cardText),
                    ),
                    const SizedBox(height: 12),
                    _PaymentLineRow(
                      label: admin.deposit.stageLabel,
                      amount: formatRm(admin.deposit.displayAmount),
                      color: isRejected
                          ? customerRed
                          : admin.deposit.status == PaymentStatus.paid
                          ? DesignTokens.confirmedGreen
                          : DesignTokens.cardText,
                      subtitle: depositDueText,
                      status:
                          isRejected ||
                              admin.deposit.status == PaymentStatus.unpaid
                          ? admin.deposit.status
                          : null,
                    ),
                    if (_hasReceipt(admin.deposit)) ...[
                      const SizedBox(height: 6),
                      _ReceiptRow(
                        label: 'View uploaded receipt',
                        tint: isRejected ? customerRed : mutedText,
                        onTap: () => showCustomerReceiptPreview(
                          context,
                          admin.deposit,
                          pdfDocumentLoader: receiptPdfDocumentLoader,
                        ),
                      ),
                    ],
                    if (isRejected) ...[
                      const SizedBox(height: 10),
                      const _InlineInfoBanner(
                        text: 'Reupload your receipt in 24 hours',
                      ),
                    ] else if (isCashUnpaid) ...[
                      const SizedBox(height: 10),
                      const _InlineInfoBanner(
                        text: 'Deposit will only be marked Paid after the admin receives your cash payment.',
                      ),
                    ],
                    const Divider(height: 24, color: Color(0xFFE0E0E0)),
                    if (!admin.requiresFullPayment &&
                        admin.deposit.status != PaymentStatus.cancelled) ...[
                      _PaymentLineRow(
                        label: admin.balance.stageLabel,
                        amount: formatRm(admin.balance.displayAmount),
                        color: admin.balance.status == PaymentStatus.paid
                            ? DesignTokens.confirmedGreen
                            : isPending || isRejected
                            ? mutedText
                            : DesignTokens.cardText,
                        subtitle: balanceDueText,
                        status:
                            status == CustomerStatus.paymentDue &&
                                !isCashUnpaid &&
                                admin.balance.status == PaymentStatus.unpaid
                            ? admin.balance.status
                            : null,
                      ),
                      if ((isRejected || isPending) &&
                          payment.stage != PaymentStage.deposit &&
                          _hasReceipt(payment)) ...[
                        const SizedBox(height: 6),
                        _ReceiptRow(
                          label: 'View uploaded receipt',
                          tint: isRejected ? customerRed : mutedText,
                          onTap: () => showCustomerReceiptPreview(
                            context,
                            payment,
                            pdfDocumentLoader: receiptPdfDocumentLoader,
                          ),
                        ),
                      ],
                    ] else ...[
                      _PaymentLineRow(
                        label: 'Full payment',
                        amount: formatRm(admin.total),
                        color: mutedText,
                      ),
                    ],
                    if (isPending) ...[
                      const SizedBox(height: 12),
                      const _InlineInfoBanner(
                        text: 'Payment verification may take a while. Thank you for your patience.',
                      ),
                    ] else if (admin.deposit.status == PaymentStatus.paid &&
                        admin.balance.status == PaymentStatus.unpaid &&
                        !admin.requiresFullPayment) ...[
                      const SizedBox(height: 12),
                      _InlineInfoBanner(
                        text: balanceDueAt == null
                            ? 'Pay ${formatRm(admin.balance.amount)} at least 1 week before your session.'
                            : 'Pay ${formatRm(admin.balance.amount)} by ${dayLabel(balanceDueAt)} ${balanceDueAt.year}, 1 week before your session.',
                      ),
                    ] else if (isCancelled) ...[
                      const SizedBox(height: 12),
                      _InlineInfoBanner(text: _cancelledText(payment)),
                    ],
                  ],
                  if (admin.isCompleted)
                    BookingFeedback(
                      key: ValueKey(bookingRef),
                      bookings: bookings,
                      bookingRef: bookingRef,
                      firestore: firestore ?? FirebaseFirestore.instance,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Primary actions
            if (isRejected || isQrUnpaid) ...[
              _FullWidthButton(
                label: 'Re-upload receipt',
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
                onPressed:
                    onReupload ??
                    () => context.push(
                      '/customer/bookings/${mine.ref}/reupload$stageQuery',
                    ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed:
                      onSwitchToCash ??
                      () => context.push(
                        '/customer/bookings/${mine.ref}/cash$stageQuery',
                      ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Switch to cash payment',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ] else if (admin.canPayBalance ||
                (admin.deposit.status == PaymentStatus.paid &&
                    admin.balance.status == PaymentStatus.unpaid &&
                    !admin.requiresFullPayment &&
                    !isCancelled)) ...[
              _FullWidthButton(
                label: 'Pay balance now',
                backgroundColor: DesignTokens.confirmedGreen,
                foregroundColor: Colors.white,
                onPressed:
                    onPayBalance ??
                    () =>
                        context.push('/customer/bookings/${mine.ref}/balance'),
              ),
            ],

            // Cancel booking — hidden once cancelled or confirmed
            if (!isCancelled && !isConfirmed) ...[
              const SizedBox(height: 10),
              _FullWidthButton(
                label: 'Cancel booking',
                backgroundColor: customerRed,
                foregroundColor: Colors.white,
                onPressed: () =>
                    _confirmAndCancel(context, bookings, mine, admin),
              ),
            ],

            // Contact studio
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: onContactStudio ?? () {},
                icon: const Icon(
                  Icons.chat_bubble_outline,
                  color: DesignTokens.studioYellow,
                  size: 18,
                ),
                label: const Text(
                  'Contact studio',
                  style: TextStyle(
                    color: DesignTokens.studioYellow,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _InlineInfoBanner extends StatelessWidget {
  const _InlineInfoBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF6CC),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline, size: 16, color: DesignTokens.cardText),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: DesignTokens.cardText, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _PaymentLineRow extends StatelessWidget {
  const _PaymentLineRow({
    required this.label,
    required this.amount,
    required this.color,
    this.subtitle,
    this.status,
  });

  final String label;
  final String amount;
  final Color color;
  final String? subtitle;
  final PaymentStatus? status;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
      if (subtitle != null || status != null) ...[
        const SizedBox(height: 4),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (status != null) PaymentChip(status: status!),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                style: const TextStyle(color: mutedText, fontSize: 12),
              ),
          ],
        ),
      ],
    ],
  );
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.tint,
    required this.onTap,
  });

  final String label;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(Icons.download_outlined, size: 18, color: tint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: TextStyle(color: tint, fontSize: 13)),
          ),
          Icon(Icons.chevron_right, size: 18, color: tint),
        ],
      ),
    ),
  );
}

class _FullWidthButton extends StatelessWidget {
  const _FullWidthButton({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.onPressed,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 52,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
    ),
  );
}
