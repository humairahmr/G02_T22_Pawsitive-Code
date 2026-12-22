import 'package:flutter/material.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

enum PaymentFixMode { reupload, cash }

class CustomerPaymentFixScreen extends StatefulWidget {
  const CustomerPaymentFixScreen({
    super.key,
    required this.bookingRef,
    required this.mode,
    required this.onDone,
    this.store,
    this.pickReceipt = selectReceiptImage,
  });

  final String bookingRef;
  final PaymentFixMode mode;
  final VoidCallback onDone;
  final MyBookingStore? store;
  final Future<SelectedReceiptImage?> Function(BuildContext) pickReceipt;

  @override
  State<CustomerPaymentFixScreen> createState() =>
      _CustomerPaymentFixScreenState();
}

class _CustomerPaymentFixScreenState extends State<CustomerPaymentFixScreen> {
  SelectedReceiptImage? _receipt;

  MyBookingStore get _store =>
      widget.store ?? studioRepository.customerBookings;

  Future<void> _pick() async {
    final receipt = await widget.pickReceipt(context);
    if (receipt == null || !mounted) return;
    setState(() => _receipt = receipt);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store == null ? studioRepository : _store,
      builder: (context, _) => _buildPaymentFix(context),
    );
  }

  Widget _buildPaymentFix(BuildContext context) {
    final admin = _store.paymentsOf(widget.bookingRef);
    if (admin == null) {
      return const Scaffold(
        backgroundColor: DesignTokens.background,
        body: Center(child: Text('Booking not found')),
      );
    }
    final pay = customerPayment(admin);
    // An old correction link must not reopen a rejected cash booking.
    if (pay.method != PaymentMethod.qrCode ||
        pay.status != PaymentStatus.rejected) {
      return CustomerPage(
        title: 'Payment update unavailable',
        fallbackLocation: '/customer/bookings/${widget.bookingRef}',
        children: const [
          Text('Return to booking details to see the latest status.'),
        ],
      );
    }
    final isCash = widget.mode == PaymentFixMode.cash;

    void submit() {
      final latest = _store.paymentsOf(widget.bookingRef);
      if (latest == null || customerPayment(latest) != pay) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Booking changed. Check the latest status.'),
          ),
        );
        return;
      }
      try {
        _store.submitPayment(
          widget.bookingRef,
          pay.stage,
          isCash ? PaymentMethod.cash : PaymentMethod.qrCode,
          receiptBytes: isCash ? null : _receipt?.bytes,
          receiptFileName: isCash ? null : _receipt?.name,
        );
      } on DomainRuleException catch (error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
        return;
      }
      widget.onDone();
    }

    final amount = StudioRules.formatSen(StudioRules.toSen(pay.amount));
    final CustomerBottomBar bottom;
    if (isCash || _receipt != null) {
      bottom = CustomerBottomBar(buttonLabel: 'Complete', onPressed: submit);
    } else {
      bottom = CustomerBottomBar(
        label: 'Receipt amount',
        value: MediaQuery.sizeOf(context).width >= 480 ? amount : null,
        buttonLabel: 'Re-upload receipt',
        buttonColor: DesignTokens.confirmedGreen,
        buttonTextColor: Colors.white,
        onPressed: _pick,
      );
    }

    return CustomerPage(
      title: 'Booking details',
      fallbackLocation: '/customer/bookings/${widget.bookingRef}',
      bottom: bottom,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            Column(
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
            const CustomerStatusPill(
              status: CustomerStatus.rejected,
              detailed: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (isCash)
          CashInstructions(
            amount: pay.amount,
            isBalance: pay.stage == PaymentStage.balance,
            dueDate: admin.balanceDueAt,
          )
        else ...[
          Text(
            'Re-upload your receipt',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          NoteBox(
            text:
                'Upload proof of your $amount payment. '
                'If you already paid, do not pay again.',
          ),
          const SizedBox(height: 16),
          Text(
            'Upload payment receipt',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          ReceiptUploadBox(
            fileName: _receipt?.name,
            height: 220,
            onPick: _pick,
            onRemove: () => setState(() => _receipt = null),
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(Icons.info_outline, size: 20, color: Colors.white60),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Make sure your receipt is clear and matches the amount to pay.',
                  style: TextStyle(color: Colors.white60),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
