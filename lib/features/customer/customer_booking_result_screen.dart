import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_booking.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';
import 'shoot.dart';

class CustomerBookingResultScreen extends StatelessWidget {
  const CustomerBookingResultScreen({
    super.key,
    required this.bookingRef,
    this.stage = PaymentStage.deposit,
    this.onViewBooking,
    this.onHome,
    this.store,
    this.receiptPdfDocumentLoader,
  });

  final String bookingRef;
  final PaymentStage stage;
  final VoidCallback? onViewBooking;
  final VoidCallback? onHome;
  final MyBookingStore? store;
  final CustomerReceiptPdfLoader? receiptPdfDocumentLoader;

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
        final p = admin.paymentFor(stage);
        final bookingStatus = customerStatus(admin);
        final title = switch (bookingStatus) {
          CustomerStatus.confirmed => 'Booking confirmed',
          CustomerStatus.pendingVerification => 'Booking submitted',
          CustomerStatus.paymentDue => 'Booking reserved',
          CustomerStatus.rejected => 'Payment needs attention',
          CustomerStatus.cancelled => 'Booking cancelled',
        };
        final icon = switch (bookingStatus) {
          CustomerStatus.confirmed => Icons.check_circle_outline,
          CustomerStatus.pendingVerification => Icons.schedule,
          CustomerStatus.paymentDue => Icons.payments_outlined,
          CustomerStatus.rejected => Icons.error_outline,
          CustomerStatus.cancelled => Icons.cancel_outlined,
        };
        final amountLabel = switch (p.status) {
          PaymentStatus.paid => 'Amount paid',
          PaymentStatus.pendingVerification => 'Amount submitted',
          PaymentStatus.unpaid || PaymentStatus.rejected => 'Amount due',
          PaymentStatus.cancelled => 'Amount',
        };

        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 48)
                        .clamp(0.0, double.infinity)
                        .toDouble(),
                    minWidth: (constraints.maxWidth - 48)
                        .clamp(0.0, double.infinity)
                        .toDouble(),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: CircleAvatar(
                          radius: 80,
                          backgroundColor: DesignTokens.studioYellow,
                          child: Icon(
                            icon,
                            size: 80,
                            color: DesignTokens.cardText,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.displayLarge,
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: CustomerStatusPill(
                          status: customerStatus(admin),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _confirmationMessage(admin, p),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 20),
                      WhiteCard(
                        child: Column(
                          children: [
                            KeyValueRow(label: 'Booking ref', value: admin.ref),
                            KeyValueRow(
                              label: 'Package',
                              value: customerPackageTitle(admin.packageName),
                            ),
                            KeyValueRow(
                              label: 'Date & time',
                              value:
                                  '${dayLabel(mine.when)} · ${timeLabel(mine.when)}',
                            ),
                            if (mine.location.trim().isNotEmpty)
                              KeyValueRow(
                                label: 'Location',
                                value: mine.location.trim(),
                              ),
                            KeyValueRow(
                              label: 'Payment stage',
                              value: p.stageLabel,
                            ),
                            KeyValueRow(
                              label: 'Payment method',
                              value: p.methodLabel,
                            ),
                            const Divider(height: 24, color: Color(0xFFE0E0E0)),
                            KeyValueRow(
                              label: amountLabel,
                              value: moneyWithCents(p.amount),
                              big: true,
                            ),
                            if (!(bookingStatus ==
                                    CustomerStatus.pendingVerification &&
                                p.status == PaymentStatus.pendingVerification))
                              PaymentChip(status: p.status),
                            if (p.receiptBytes != null ||
                                p.receiptStoragePath != null ||
                                p.receiptFileName != null) ...[
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () => showCustomerReceiptPreview(
                                  context,
                                  p,
                                  pdfDocumentLoader: receiptPdfDocumentLoader,
                                ),
                                icon: const Icon(Icons.receipt_long_outlined),
                                label: const Text('View uploaded receipt'),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 56,
                        child: FilledButton(
                          onPressed: onViewBooking,
                          style: FilledButton.styleFrom(
                            backgroundColor: DesignTokens.studioYellow,
                            foregroundColor: DesignTokens.cardText,
                          ),
                          child: const Text(
                            'View booking',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 56,
                        child: OutlinedButton(
                          onPressed: onHome,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(
                              color: Colors.white,
                              width: 1.5,
                            ),
                          ),
                          child: const Text(
                            'Back to home',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _confirmationMessage(AdminBooking booking, PaymentReview payment) {
    if (booking.isConfirmed) {
      return 'Your booking is fully paid. No further payment is due.';
    }
    if (payment.status == PaymentStatus.pendingVerification) {
      return 'We’ll verify your ${payment.stageWord} receipt within 24 hours. '
          'You’ll get an email and SMS once it’s approved.';
    }
    if (payment.status == PaymentStatus.paid) {
      if (booking.balance.status == PaymentStatus.pendingVerification) {
        return 'Your ${payment.stageWord} payment is approved. '
            'Your balance payment is pending verification.';
      }
      if (booking.balance.status == PaymentStatus.rejected) {
        return 'Your ${payment.stageWord} payment is approved. '
            'The balance payment was rejected. View booking details for next steps.';
      }
      if (booking.balance.status == PaymentStatus.cancelled) {
        return 'Your ${payment.stageWord} payment is approved. '
            'The balance payment was cancelled. View booking details for next steps.';
      }
      if (booking.balance.amount > 0) {
        return 'Your ${payment.stageWord} payment is approved. '
            'The remaining balance of ${moneyWithCents(booking.balance.amount)} '
            'is still due.';
      }
      return 'Your ${payment.stageWord} payment is approved.';
    }
    if (payment.status == PaymentStatus.unpaid &&
        payment.method == PaymentMethod.cash) {
      return 'Your slot is held. Pay ${moneyWithCents(payment.amount)} in person '
          'when you arrive. We’ll email and SMS a reminder.';
    }
    if (payment.status == PaymentStatus.rejected) {
      return 'Your ${payment.stageWord} payment was rejected. '
          'View booking details for next steps.';
    }
    if (payment.status == PaymentStatus.cancelled) {
      return 'Your ${payment.stageWord} payment was cancelled. '
          'View booking details for next steps.';
    }
    return 'This ${payment.stageWord} payment is not recorded as paid. '
        'View booking details for next steps.';
  }
}
