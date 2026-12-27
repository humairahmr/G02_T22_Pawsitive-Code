import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repositories.dart';
import '../../core/state/studio_repository.dart';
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
    this.initialMethod = PaymentMethod.qrCode,
    this.isBalance,
    this.fallbackLocation = '/customer/booking',
    this.dueDate,
    this.pickReceipt,
    this.slotDate,
    this.timeSlot,
    this.slotDuration = const Duration(hours: 1),
  });

  final String reference;

  /// What is paid now (deposit or balance).
  final double amount;

  /// Shown at the bottom for QR payments.
  final double total;
  final String title;

  /// null = no stepper (used for balance and retry payments).
  final String? firstStepLabel;
  final String completeLabel;
  final PaymentMethod initialMethod;
  final bool? isBalance;
  final String fallbackLocation;
  final DateTime? dueDate;
  final Future<SelectedReceiptImage?> Function(BuildContext)? pickReceipt;
  final DateTime? slotDate;
  final String? timeSlot;
  final Duration slotDuration;
  final FutureOr<Object?> Function(
    PaymentMethod method, {
    Uint8List? receiptBytes,
    String? receiptFileName,
  })
  onComplete;

  @override
  State<CustomerPaymentScreen> createState() => _CustomerPaymentScreenState();
}

class _CustomerPaymentScreenState extends State<CustomerPaymentScreen> {
  late PaymentMethod _method;
  SelectedReceiptImage? _receipt;
  bool _isPickingReceipt = false;
  bool _isSubmitting = false;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod;
  }

  bool get _isQr => _method == PaymentMethod.qrCode;
  bool get _isBalance => widget.isBalance ?? widget.firstStepLabel == null;
  String get _displayReference =>
      _isBalance ? '${widget.reference}-BAL' : widget.reference;
  bool get _canComplete => !_isQr || _receipt != null;

  Future<void> _pick() async {
    if (_isPickingReceipt || _isSubmitting) return;
    setState(() {
      _isPickingReceipt = true;
      _inputError = null;
    });
    try {
      final receipt = await (widget.pickReceipt ?? selectReceiptImage)(context);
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
      final outcome = await widget.onComplete(
        _method,
        receiptBytes: _isQr ? _receipt?.bytes : null,
        receiptFileName: _isQr ? _receipt?.name : null,
      );
      if (outcome is BookingCreationResult && !outcome.success) {
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        await _showSlotConflictDialog(
          outcome.errorMessage ?? 'That time was just taken.',
          outcome.suggestedAlternatives,
        );
        return;
      }
      await studioRepository.flush();
      if (messenger.mounted) {
        final message = _isQr
            ? (_isBalance
                  ? 'Balance payment submitted! Awaiting verification.'
                  : 'Booking submitted! Awaiting verification.')
            : (_isBalance
                  ? 'Cash payment selected. Balance is due at the studio.'
                  : 'Booking reserved! Cash payment due within 24 hours.');
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    } on DomainRuleException catch (error) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(error.message)));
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

  Future<void> _showSlotConflictDialog(
    String message,
    List<DateTime> alternatives,
  ) async {
    final lower = message.toLowerCase();
    final isAuthError = lower.contains('sign in');
    final isSlotConflict =
        alternatives.isNotEmpty || lower.contains('just taken');
    final bodyText = isAuthError
        ? 'Your session is missing or has expired. Sign in again to finish booking.'
        : isSlotConflict
        ? 'Pick one of the nearest available dates or return to the calendar:'
        : 'Your booking was not saved. Please try again.';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          message,
          style: const TextStyle(
            color: DesignTokens.cardText,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bodyText,
              style: const TextStyle(color: DesignTokens.cardText),
            ),
            if (isSlotConflict && alternatives.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final alt in alternatives)
                    ActionChip(
                      label: Text(dayLabel(alt)),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        context.pop(alt);
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          if (isAuthError) ...[
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: DesignTokens.cardText,
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                context.go('/customer/login');
              },
              child: const Text('Sign in'),
            ),
          ] else if (isSlotConflict)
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
            )
          else
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
        ],
      ),
    );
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
      fallbackLocation: widget.fallbackLocation,
      stepper: widget.firstStepLabel == null
          ? null
          : CheckoutStepper(current: 3, firstLabel: widget.firstStepLabel!),
      bottom: SafeArea(
        top: false,
        child: Container(
          color: DesignTokens.background,
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(
              onPressed: _isSubmitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: DesignTokens.cardText,
                shape: const StadiumBorder(),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: DesignTokens.cardText,
                      ),
                    )
                  : Text(
                      widget.completeLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
            ),
          ),
        ),
      ),

      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: DesignTokens.studioYellow,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 16,
            runSpacing: 12,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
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
                      fontWeight: FontWeight.bold,
                      fontSize: 32,
                    ),
                  ),
                ],
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Reference',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    _displayReference,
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
          cashSubtitle: _isBalance
              ? '7 days before shoot.'
              : 'Pay within 24 hours.',
          onChanged: (m) => setState(() {
            _method = m;
            _inputError = null;
          }),
        ),
        const SizedBox(height: 16),
        if (_isQr) ...[
          QrPaymentCard(reference: _displayReference),
          _heading(
            _isBalance ? 'Upload balance receipt' : 'Upload payment receipt',
          ),
          ReceiptUploadBox(
            fileName: _receipt?.name,
            onPick: _pick,
            onRemove: () => setState(() => _receipt = null),
            isLoading: _isPickingReceipt,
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
                  _inputError ??
                      (_receipt == null
                          ? '${widget.completeLabel} unlocks after you attach a receipt.'
                          : _isBalance
                          ? 'Receipt attached. You can submit your balance payment.'
                          : 'Receipt attached. You can complete your booking.'),
                  style: TextStyle(
                    color: _inputError != null
                        ? customerRed
                        : _receipt == null
                        ? Colors.white60
                        : const Color(0xFF5BC26A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Text(
                'Status after submit:',
                style: TextStyle(color: Colors.white60),
              ),
              CustomerStatusPill(status: CustomerStatus.pendingVerification),
            ],
          ),
        ] else ...[
          CashInstructions(
            amount: widget.amount,
            isBalance: _isBalance,
            dueDate: widget.dueDate,
          ),
          const SizedBox(height: 12),
          const Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Text(
                'Status after submit:',
                style: TextStyle(color: Colors.white60),
              ),
              CustomerStatusPill(status: CustomerStatus.paymentDue),
            ],
          ),
        ],
      ],
    );
  }
}
