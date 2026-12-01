import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

class CustomerBookingResultScreen extends StatelessWidget {
  const CustomerBookingResultScreen({
    super.key,
    required this.bookingRef,
    this.stage = PaymentStage.deposit,
    this.onViewBooking,
    this.onHome,
    this.store,
  });

  final String bookingRef;
  final PaymentStage stage;
  final VoidCallback? onViewBooking;
  final VoidCallback? onHome;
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
        final p = admin.paymentFor(stage);
        final pending = p.status == PaymentStatus.pendingVerification;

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
                            pending ? Icons.schedule : Icons.payments_outlined,
                            size: 80,
                            color: DesignTokens.cardText,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        pending ? 'Booking submitted' : 'Booking reserved',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontSize: 42),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: CustomerStatusPill(
                          status: pending
                              ? CustomerStatus.pendingVerification
                              : CustomerStatus.paymentDue,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        pending
                            ? 'We’ll verify your receipt within 24 hours. '
                                  'You’ll get an email and SMS once it’s approved.'
                            : 'Your slot is held. Pay ${formatRm(p.amount)} in person '
                                  'when you arrive. We’ll email and SMS a reminder.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 17,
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
                              value: admin.packageName,
                            ),
                            KeyValueRow(
                              label: 'Date & time',
                              value:
                                  '${dayLabel(mine.when)} · ${timeLabel(mine.when)}',
                            ),
                            KeyValueRow(
                              label: 'Payment method',
                              value: p.methodLabel,
                            ),
                            const Divider(height: 24, color: Color(0xFFE0E0E0)),
                            KeyValueRow(
                              label: pending ? 'Amount paid' : 'Amount due',
                              value: formatRm(p.amount),
                              big: true,
                            ),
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
                              fontSize: 17,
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
                              fontSize: 17,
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
}
