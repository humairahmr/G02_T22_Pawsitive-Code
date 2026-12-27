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
        final isBalance = stage == PaymentStage.balance;
        final title = switch (bookingStatus) {
          CustomerStatus.confirmed => 'Booking confirmed',
          CustomerStatus.pendingVerification =>
            isBalance ? 'Payment submitted' : 'Booking submitted',
          CustomerStatus.paymentDue =>
            isBalance ? 'Payment submitted' : 'Booking reserved',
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
                              value: moneyWithCents(p.displayAmount),
                              big: true,
                            ),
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

  String _balanceDeadline(AdminBooking booking) {
    final due = booking.balanceDueAt;

    return due == null
        ? '7 days before your shoot'
        : 'by ${dayLabel(due)} ${due.year}';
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
            'is due ${_balanceDeadline(booking)}.';
      }
      return 'Your ${payment.stageWord} payment is approved.';
    }
    if (payment.status == PaymentStatus.unpaid &&
        payment.method == PaymentMethod.cash) {
      final due = booking.depositCashDueAt;
      final deadline = payment.stage == PaymentStage.balance
          ? _balanceDeadline(booking)
          : due == null
          ? 'within 24 hours of booking'
          : 'by ${formatDateTime(due)}';
      return 'Pay ${moneyWithCents(payment.amount)} at the studio $deadline.';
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
