import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_booking.dart';
import '../admin/models/payment_review.dart';
import 'booking_feedback.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';
import 'shoot.dart';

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
    this.receiptPdfDocumentLoader,
  });

  final String bookingRef;
  final MyBookingStore? store;
  final FirebaseFirestore? firestore;
  final VoidCallback? onReupload;
  final VoidCallback? onSwitchToCash;
  final VoidCallback? onPayBalance;
  final VoidCallback? onCancel;
  final CustomerReceiptPdfLoader? receiptPdfDocumentLoader;

  MyBookingStore get _store => store ?? studioRepository.customerBookings;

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

  /// Tells the customer who cancelled the booking and, if the studio did,
  /// the reason they gave.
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
    final target = admin.current;
    bookings.payments.replaceBooking(
      admin.withPayment(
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
        final depositDueText = _depositDueText(admin);
        final balanceDueText = _balanceDueText(admin);
        final depositCashDueAt = admin.depositCashDueAt;
        final balanceDueAt = admin.balanceDueAt;
        final reuploadDueAt = admin.reuploadDueAt;
        final canCancel =
            status != CustomerStatus.cancelled &&
            status != CustomerStatus.confirmed &&
            !admin.isCompleted;

        return CustomerPage(
          title: 'Booking details',
          fallbackLocation: '/customer/home',
          children: [
            if (payment.rejectionNote != null &&
                payment.rejectionNote!.isNotEmpty &&
                status == CustomerStatus.rejected) ...[
              NoteBox(
                text: 'Note from the studio: "${payment.rejectionNote!}"',
                color: const Color(0xFFFDECEA),
                textColor: customerRed,
                icon: Icons.error_outline,
              ),
              const SizedBox(height: 16),
            ],
            if (admin.deposit.method == PaymentMethod.cash &&
                admin.deposit.status == PaymentStatus.unpaid &&
                status == CustomerStatus.paymentDue) ...[
              NoteBox(
                text: depositCashDueAt == null
                    ? 'Deposit is only marked Paid after the admin receives your cash payment within 24 hours.'
                    : 'Deposit is only marked Paid after the admin receives your cash payment. Please pay by ${_dateTimeLabel(depositCashDueAt)}.',
              ),
              const SizedBox(height: 16),
            ],
            WhiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customerPackageTitle(admin.packageName),
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.w900,
                      fontSize: 24,
                    ),
                  ),
                  const SizedBox(height: 8),
                  KeyValueRow(label: 'Booking ref', value: mine.ref),
                  KeyValueRow(
                    label: 'Date',
                    value: '${dayLabel(mine.when)} ${mine.when.year}',
                  ),
                  KeyValueRow(label: 'Time', value: timeLabel(mine.when)),
                  if (mine.location.trim().isNotEmpty)
                    KeyValueRow(label: 'Location', value: mine.location),
                  if (mine.locationLatitude != null &&
                      mine.locationLongitude != null)
                    KeyValueRow(
                      label: 'Pinned coordinates',
                      value:
                          '${mine.locationLatitude!.toStringAsFixed(5)}, ${mine.locationLongitude!.toStringAsFixed(5)}',
                    ),
                  if (mine.note != null && mine.note!.isNotEmpty)
                    KeyValueRow(label: 'Special request', value: mine.note!),
                  KeyValueRow(label: 'Total', value: formatRm(admin.total)),
                  const SizedBox(height: 8),
                  CustomerStatusPill(
                    status: status,
                    completed: admin.isCompleted,
                    detailed: status == CustomerStatus.rejected,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            WhiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Payment details',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (status == CustomerStatus.confirmed) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 48,
                              color: DesignTokens.confirmedGreen,
                            ),
                            SizedBox(height: 8),
                            Text(
                              "You've completed your full payment",
                              textAlign: TextAlign.center,
                              style: TextStyle(color: mutedText, fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                    KeyValueRow(label: 'Method', value: payment.methodLabel),
                    const SizedBox(height: 6),
                    PaymentChip(status: payment.status),
                  ] else ...[
                    KeyValueRow(
                      label: admin.deposit.stageLabel,
                      value: formatRm(admin.deposit.amount),
                    ),
                    KeyValueRow(
                      label: 'Method',
                      value: admin.deposit.methodLabel,
                    ),
                    if (depositDueText != null)
                      Text(
                        depositDueText,
                        style: const TextStyle(color: mutedText, fontSize: 13),
                      ),
                    const SizedBox(height: 6),
                    PaymentChip(status: admin.deposit.status),
                    if (!admin.requiresFullPayment) ...[
                      const Divider(height: 24, color: Color(0xFFE0E0E0)),
                      KeyValueRow(
                        label: admin.balance.stageLabel,
                        value: formatRm(admin.balance.amount),
                      ),
                      if (admin.balance.status != PaymentStatus.unpaid)
                        KeyValueRow(
                          label: 'Method',
                          value: admin.balance.methodLabel,
                        ),
                      if (balanceDueText != null)
                        Text(
                          balanceDueText,
                          style: const TextStyle(
                            color: mutedText,
                            fontSize: 13,
                          ),
                        ),
                      const SizedBox(height: 6),
                      PaymentChip(status: admin.balance.status),
                    ],
                  ],
                  if (status == CustomerStatus.pendingVerification) ...[
                    const SizedBox(height: 12),
                    const NoteBox(
                      text: 'Payment verification may take a while. Thank you for your patience.',
                    ),
                  ] else if (status == CustomerStatus.rejected) ...[
                    const SizedBox(height: 12),
                    NoteBox(
                      text: reuploadDueAt == null
                          ? 'Please re-upload your receipt or switch to cash within 24 hours.'
                          : 'Please re-upload your receipt or switch to cash by ${_dateTimeLabel(reuploadDueAt)}.',
                    ),
                  ] else if (admin.deposit.status == PaymentStatus.paid &&
                      admin.balance.status == PaymentStatus.unpaid &&
                      !admin.requiresFullPayment) ...[
                    const SizedBox(height: 12),
                    NoteBox(
                      text: balanceDueAt == null
                          ? 'Pay ${formatRm(admin.balance.amount)} at least 1 week before your session.'
                          : 'Pay ${formatRm(admin.balance.amount)} by ${dayLabel(balanceDueAt)} ${balanceDueAt.year}, 1 week before your session.',
                    ),
                  ] else if (status == CustomerStatus.cancelled) ...[
                    const SizedBox(height: 12),
                    NoteBox(
                      text: _cancelledText(payment),
                      color: const Color(0xFFEEEEEE),
                      textColor: DesignTokens.cardText,
                    ),
                  ],
                  if (_hasReceipt(payment)) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => showCustomerReceiptPreview(
                        context,
                        payment,
                        pdfDocumentLoader: receiptPdfDocumentLoader,
                      ),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('View uploaded receipt'),
                    ),
                  ],
                  if (payment.stage != PaymentStage.deposit &&
                      _hasReceipt(admin.deposit)) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => showCustomerReceiptPreview(
                        context,
                        admin.deposit,
                        pdfDocumentLoader: receiptPdfDocumentLoader,
                      ),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('View deposit receipt'),
                    ),
                  ],
                  if (payment.status == PaymentStatus.rejected &&
                      onReupload != null)
                    _ActionButton(
                      label: 'Upload a new receipt',
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      onPressed: onReupload!,
                    ),
                  if (payment.status == PaymentStatus.rejected &&
                      onSwitchToCash != null)
                    _ActionButton(
                      label: 'Switch to cash',
                      onPressed: onSwitchToCash!,
                    ),
                  if (admin.canPayBalance && onPayBalance != null)
                    _ActionButton(
                      label: 'Pay balance',
                      backgroundColor: DesignTokens.confirmedGreen,
                      foregroundColor: Colors.white,
                      onPressed: onPayBalance!,
                    ),
                  if (admin.isCompleted)
                    BookingFeedback(
                      key: ValueKey(bookingRef),
                      bookings: bookings,
                      bookingRef: bookingRef,
                      firestore: firestore ?? FirebaseFirestore.instance,
                    ),
                  if (canCancel)
                    _ActionButton(
                      label: 'Cancel booking',
                      backgroundColor: customerRed,
                      foregroundColor: Colors.white,
                      onPressed: () =>
                          _confirmAndCancel(context, bookings, mine, admin),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String label;
  final VoidCallback onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SizedBox(
      width: double.infinity,
      child: backgroundColor == null
          ? OutlinedButton(onPressed: onPressed, child: Text(label))
          : FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: backgroundColor,
                foregroundColor: foregroundColor ?? Colors.white,
              ),
              child: Text(label),
            ),
    ),
  );
}
