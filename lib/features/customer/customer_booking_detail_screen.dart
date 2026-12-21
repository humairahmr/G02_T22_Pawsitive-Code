import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

class CustomerBookingDetailScreen extends StatelessWidget {
  const CustomerBookingDetailScreen({
    super.key,
    required this.bookingRef,
    this.store,
    this.onReupload,
    this.onSwitchToCash,
    this.onPayBalance,
    this.receiptPdfDocumentLoader,
  });

  final String bookingRef;
  final MyBookingStore? store;
  final VoidCallback? onReupload;
  final VoidCallback? onSwitchToCash;
  final VoidCallback? onPayBalance;
  final CustomerReceiptPdfLoader? receiptPdfDocumentLoader;

  MyBookingStore get _store => store ?? studioRepository.customerBookings;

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

        final payment = customerPayment(admin);
        return CustomerPage(
          title: 'Booking details',
          fallbackLocation: '/customer/home',
          children: [
            WhiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    admin.packageName,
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
                  CustomerStatusPill(status: customerStatus(admin)),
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
                  KeyValueRow(
                    label: payment.stageLabel,
                    value: formatRm(payment.amount),
                  ),
                  KeyValueRow(label: 'Method', value: payment.methodLabel),
                  const SizedBox(height: 8),
                  PaymentChip(status: payment.status),
                  if (payment.rejectionNote != null &&
                      payment.rejectionNote!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      payment.rejectionNote!,
                      style: const TextStyle(color: customerRed),
                    ),
                  ],
                  if (payment.receiptBytes != null ||
                      payment.receiptStoragePath != null ||
                      payment.receiptFileName != null) ...[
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
                      (admin.deposit.receiptFileName != null ||
                          admin.deposit.receiptBytes != null ||
                          admin.deposit.receiptStoragePath != null)) ...[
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
                      onPressed: onReupload!,
                    ),
                  if (payment.status == PaymentStatus.pendingVerification &&
                      onSwitchToCash != null)
                    _ActionButton(
                      label: 'Switch to cash',
                      onPressed: onSwitchToCash!,
                    ),
                  if (admin.canPayBalance && onPayBalance != null)
                    _ActionButton(
                      label: 'Pay balance',
                      onPressed: onPayBalance!,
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
  const _ActionButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SizedBox(
      width: double.infinity,
      child: OutlinedButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}
