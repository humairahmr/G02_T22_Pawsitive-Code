import 'dart:typed_data';

import 'package:flutter/material.dart';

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
  final void Function(
    PaymentMethod method, {
    Uint8List? receiptBytes,
    String? receiptFileName,
  })
  onComplete;

  @override
  State<CustomerPaymentScreen> createState() => _CustomerPaymentScreenState();
}

class _CustomerPaymentScreenState extends State<CustomerPaymentScreen> {
  PaymentMethod _method = PaymentMethod.qrCode;
  SelectedReceiptImage? _receipt;

  bool get _isQr => _method == PaymentMethod.qrCode;
  bool get _canComplete => !_isQr || _receipt != null;

  Future<void> _pick() async {
    final receipt = await selectReceiptImage(context);
    if (receipt == null || !mounted) return;
    setState(() => _receipt = receipt);
  }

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
        onPressed: _canComplete
            ? () => widget.onComplete(
                _method,
                receiptBytes: _isQr ? _receipt?.bytes : null,
                receiptFileName: _isQr ? _receipt?.name : null,
              )
            : null,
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
            fileName: _receipt?.name,
            onPick: _pick,
            onRemove: () => setState(() => _receipt = null),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                _receipt == null ? Icons.info_outline : Icons.check,
                size: 20,
                color: _receipt == null
                    ? Colors.white60
                    : const Color(0xFF5BC26A),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _receipt == null
                      ? '${widget.completeLabel} unlocks after you attach a receipt.'
                      : 'Receipt attached. You can complete your booking.',
                  style: TextStyle(
                    color: _receipt == null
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
