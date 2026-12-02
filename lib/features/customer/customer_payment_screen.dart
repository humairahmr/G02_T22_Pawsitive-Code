import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/design_tokens.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

class CustomerPaymentScreen extends StatefulWidget {
  const CustomerPaymentScreen({
    super.key,
    required this.reference,
    required this.amount,
    required this.total,
    required this.onComplete,
    this.title = 'Payment',
    this.firstStepLabel,
    this.completeLabel = 'Complete booking',
  });

  final String reference;

  /// What is paid now (deposit or balance).
  final double amount;

  /// Shown at the bottom for QR payments.
  final double total;
  final String title;

  /// null = no stepper (used for the balance payment).
  final String? firstStepLabel;
  final String completeLabel;
  final ValueChanged<PaymentMethod> onComplete;

  @override
  State<CustomerPaymentScreen> createState() => _CustomerPaymentScreenState();
}

class _CustomerPaymentScreenState extends State<CustomerPaymentScreen> {
  PaymentMethod _method = PaymentMethod.qrCode;
  String? _file;

  bool get _isQr => _method == PaymentMethod.qrCode;
  bool get _canComplete => !_isQr || _file != null;

<<<<<<< HEAD
  // Simulated upload. Swap for file_picker / image_picker later.
  void _pick() => setState(
    () => _file = 'receipt-${myBookingStore.customerName.toLowerCase()}.jpg',
  );
=======
  Future<void> _pick() async {
    if (_isPickingReceipt || _isSubmitting) return;
    setState(() {
      _isPickingReceipt = true;
      _inputError = null;
    });
    try {
      final receipt = await selectReceiptImage(context);
      if (receipt != null && mounted) {
        setState(() => _receipt = receipt);
      }
    } finally {
      if (mounted) setState(() => _isPickingReceipt = false);
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting || _isPickingReceipt) return;
    if (!_canComplete) {
      const message = 'Please attach a payment receipt before continuing.';
      setState(() => _inputError = message);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(message)));
      return;
    }

    final reservationId = widget.reference;
    final date = widget.slotDate;
    final time = widget.timeSlot;
    if (date != null &&
        time != null &&
        !studioRepository.tryReserveSlot(
          reservationId,
          date,
          time,
          duration: widget.slotDuration,
        )) {
      final alternatives = studioRepository.findNearestAvailableDates(
        date,
        timeSlot: time,
        duration: widget.slotDuration,
      );
      final altText = alternatives.isEmpty
          ? 'Please pick another date on the calendar.'
          : 'Nearest available: ${alternatives.map(dayLabel).join(', ')}';
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text(
            'That time was just taken',
            style: TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            altText,
            style: const TextStyle(color: DesignTokens.cardText),
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                context.go('/customer/booking');
              },
              child: const Text('Back to calendar'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _inputError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      widget.onComplete(
        _method,
        receiptBytes: _isQr ? _receipt?.bytes : null,
        receiptFileName: _isQr ? _receipt?.name : null,
      );
      await studioRepository.flush();
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              date == null
                  ? 'Payment submitted.'
                  : 'Booking submitted! Awaiting verification.',
            ),
          ),
        );
      }
    } on StudioPersistenceException catch (error) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not save your booking: $error')),
        );
      }
    } finally {
      studioRepository.releaseSlotReservation(reservationId);
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
>>>>>>> 3a371fa (connect both the function of admin to customer)

  Widget _heading(String t) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      t,
      style: Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w900),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return CustomerPage(
      title: widget.title,
      fallbackLocation: '/customer/booking',
      stepper: widget.firstStepLabel == null
          ? null
          : CheckoutStepper(current: 3, firstLabel: widget.firstStepLabel!),
      bottom: CustomerBottomBar(
        label: _isQr ? 'Total' : 'Pay on arrival',
        value: formatRm(_isQr ? widget.total : widget.amount),
        buttonLabel: widget.completeLabel,
        onPressed: _canComplete ? () => widget.onComplete(_method) : null,
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: DesignTokens.studioYellow,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Amount to pay',
                      style: TextStyle(color: DesignTokens.cardText),
                    ),
                    Text(
                      moneyWithCents(widget.amount),
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.w900,
                        fontSize: 40,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'Reference',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    widget.reference,
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        _heading('Payment method'),
        PaymentMethodCards(
          selected: _method,
          onChanged: (m) => setState(() => _method = m),
        ),
        const SizedBox(height: 16),
        if (_isQr) ...[
          QrPaymentCard(reference: widget.reference),
          _heading('Upload payment receipt'),
          ReceiptUploadBox(
            fileName: _file,
            onPick: _pick,
            onRemove: () => setState(() => _file = null),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                _file == null ? Icons.info_outline : Icons.check,
                size: 20,
                color: _file == null ? Colors.white60 : const Color(0xFF5BC26A),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _file == null
                      ? '${widget.completeLabel} unlocks after you attach a receipt.'
                      : 'Receipt attached. You can complete your booking.',
                  style: TextStyle(
                    color: _file == null
                        ? Colors.white60
                        : const Color(0xFF5BC26A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text(
                'Status after submit:',
                style: TextStyle(color: Colors.white60),
              ),
              const SizedBox(width: 10),
              const CustomerStatusPill(
                status: CustomerStatus.pendingVerification,
              ),
            ],
          ),
        ] else
          CashInstructions(amount: widget.amount),
      ],
    );
  }
}
