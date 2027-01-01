import '../booking_amendment.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/save_tracker.dart';
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import 'models/admin_booking.dart';
import 'models/payment_review.dart';
import '../customer/models/my_booking.dart';
import 'admin_payment_sheets.dart';
import 'admin_payment_status_pill.dart';

const _dark = DesignTokens.cardText;

class AdminBookingDetailScreen extends StatefulWidget {
  const AdminBookingDetailScreen({
    super.key,
    required this.bookingRef,
    this.stage = PaymentStage.deposit,
    this.store,
    this.pdfLoader = PdfDocument.openData,
    this.backLocation = '/admin/bookings',
  });

  final String bookingRef;
  final PaymentStage stage;
  final BookingStore? store;
  final String backLocation;
  final Future<PdfDocument> Function(Uint8List) pdfLoader;

  @override
  State<AdminBookingDetailScreen> createState() =>
      _AdminBookingDetailScreenState();
}

class _AdminBookingDetailScreenState extends State<AdminBookingDetailScreen> {
  String? _banner;
  bool _bannerIsSuccess = true;
  bool _isSaving = false;

  BookingStore get _store => widget.store ?? studioRepository.bookings;

  Duration _durationForBooking(String ref) {
    final booking = studioRepository.bookings.byRef(ref);
    final durationHours = booking == null
        ? 1.0
        : studioRepository.packages.packages
                  .where((item) => item.name == booking.packageName)
                  .fold<double?>(
                    null,
                    (duration, item) => duration ?? item.durationHours,
                  ) ??
              1.0;
    return Duration(minutes: (durationHours * 60).round());
  }

  Future<void> _apply(
    PaymentReview next, {
    required bool ok,
    bool allowReuploadRequest = false,
  }) async {
    if (_isSaving) return;
    final booking = studioRepository.customerBookings.studioBookingByRef(
      next.bookingRef,
    );
    final reservationId = 'admin:${next.bookingRef}';
    if (next.status == PaymentStatus.paid &&
        booking != null &&
        !studioRepository.tryReserveSlot(
          reservationId,
          booking.when,
          timeLabel(booking.when),
          duration: _durationForBooking(next.bookingRef),
          excludeBookingRef: booking.ref,
          enforceWorkingHours: false,
        )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The slot is no longer available. Review the studio schedule '
            'before confirming this booking.',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      if (widget.store != null) {
        final current = _store.byRef(next.bookingRef)?.paymentFor(next.stage);
        StudioRules.assertTransition(
          current?.status ?? next.status,
          next.status,
          method: current?.method,
          allowReuploadRequest: allowReuploadRequest,
        );
        _store.updatePayment(next);
      } else {
        await studioRepository.transitionPaymentStatus(
          bookingRef: next.bookingRef,
          stage: next.stage,
          nextStatus: next.status,
          actor: 'Admin',
          note: next.rejectionNote,
          receivedAmount: next.receivedAmount,
          receivedAt: next.receivedAt,
          allowReuploadRequest: allowReuploadRequest,
        );
      }
      // Only report success once the server has the change.
      final save = _store.whenSaved(next.bookingRef);
      if (!await confirmedWithin(save)) {
        if (mounted) {
          setState(() {
            _banner =
                'Waiting for connection. The ${next.stageWord} '
                'payment will update when you are back online.';
            _bannerIsSuccess = false;
          });
        }
        await save;
      }
      if (!mounted) return;
      setState(() {
        _banner = '${next.stageLabel} payment ${ok ? 'approved' : 'rejected'}';
        _bannerIsSuccess = ok;
      });
      final updated = _store.byRef(next.bookingRef);
      final message = switch (next.status) {
        PaymentStatus.paid =>
          (updated?.isConfirmed ?? false)
              ? 'Booking confirmed'
              : 'Deposit paid · balance due ${updated?.balanceDue ?? '1 week before shoot'}',
        PaymentStatus.rejected =>
          next.method == PaymentMethod.cash
              ? 'Cash payment rejected · calendar slot released'
              : 'Receipt rejected · customer has 24 hours to update',
        PaymentStatus.cancelled => 'Booking cancelled & calendar slot freed',
        PaymentStatus.unpaid => 'Requested a new receipt from customer',
        PaymentStatus.pendingVerification =>
          '${next.stageLabel} status updated',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } on DomainRuleException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on StudioPersistenceException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save: ${e.message}')));
      }
    } on SaveConflict catch (e) {
      // Another admin got there first: nothing to retry.
      if (mounted) {
        setState(() {
          _banner = e.message;
          _bannerIsSuccess = false;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _banner =
              '${next.stageLabel} payment not updated. '
              '${saveFailureText(error)}';
          _bannerIsSuccess = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not save. ${saveFailureText(error)}'),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () {
                if (mounted) {
                  _apply(
                    next,
                    ok: ok,
                    allowReuploadRequest: allowReuploadRequest,
                  );
                }
              },
            ),
          ),
        );
      }
    } finally {
      if (next.status == PaymentStatus.paid) {
        studioRepository.releaseSlotReservation(reservationId);
      }
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<bool> _confirmSlotConflict(PaymentReview payment) async {
    if (payment.stage != PaymentStage.deposit) return true;
    final booking = studioRepository.customerBookings.studioBookingByRef(
      payment.bookingRef,
    );
    if (booking == null ||
        studioRepository.isSlotAvailable(
          booking.when,
          timeLabel(booking.when),
          excludeBookingRef: booking.ref,
          duration: _durationForBooking(payment.bookingRef),
          enforceWorkingHours: false,
        )) {
      return true;
    }

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Schedule conflict'),
        content: const Text(
          'This booking overlaps another shoot or a studio blockout. '
          'Resolve the conflict before confirming it.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
    return false;
  }

  Future<void> _markCashPaid(PaymentReview p) async {
    if (!await _confirmSlotConflict(p) || !mounted) return;
    final booking = _store.byRef(p.bookingRef);
    if (booking == null) return;
    final result = await showReviewCashSheet(
      context,
      payment: p,
      booking: booking,
    );
    if (result == null || !mounted) return;
    await _apply(
      p.copyWith(
        status: PaymentStatus.paid,
        receivedAmount: result.amount,
        receivedAt: result.receivedOn,
      ),
      ok: true,
    );
  }

  Future<void> _approveQr(PaymentReview p) async {
    if (!await _confirmSlotConflict(p) || !mounted) return;
    final ok = await showApprovePaymentSheet(context, payment: p);
    if (ok != true || !mounted) return;
    await _apply(
      p.copyWith(
        status: PaymentStatus.paid,
        receivedAmount: p.amount,
        receivedAt: DateTime.now(),
      ),
      ok: true,
    );
  }

  Future<void> _reject(PaymentReview p) async {
    final result = await showRejectSheet(context, payment: p);
    if (result == null || !mounted) return;
    final reason = result.note.isEmpty ? result.reason : result.note;
    final confirmed = await _confirmDestructive(
      title: 'Reject ${p.customerName}\'s ${p.stageWord}?',
      message: p.method == PaymentMethod.cash
          ? 'Reason: "$reason". The slot will be released and the customer will need to book again.'
          : 'Reason: "$reason". The customer will be asked to fix it.',
      confirmLabel: 'Reject payment',
    );
    if (!confirmed || !mounted) return;
    await _apply(
      p.copyWith(status: PaymentStatus.rejected, rejectionNote: reason),
      ok: false,
    );
  }

  Future<void> _askForNewReceipt(PaymentReview p) async {
    final confirmed = await _confirmDestructive(
      title: 'Ask ${p.customerName} for a new receipt?',
      message: 'This resets ${p.stageWord} to unpaid so they can re-upload.',
      confirmLabel: 'Request new receipt',
    );
    if (!confirmed || !mounted) return;
    await _apply(
      p.copyWith(
        status: PaymentStatus.unpaid,
        rejectionNote: 'Please upload a clearer receipt.',
      ),
      ok: false,
      allowReuploadRequest: true,
    );
  }

  Future<void> _cancelConfirmedBooking(AdminBooking b, PaymentReview p) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => _CancelReasonDialog(
        title:
            'Cancel ${b.customerName}\'s ${b.packageName} on ${b.dateLabel}?',
      ),
    );
    if (reason == null || !mounted) return;
    await _apply(
      p.copyWith(status: PaymentStatus.cancelled, rejectionNote: reason),
      ok: false,
    );
  }

  Future<bool> _confirmDestructive({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          title,
          style: const TextStyle(color: _dark, fontWeight: FontWeight.bold),
        ),
        content: Text(message, style: const TextStyle(color: Colors.black87)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: paymentRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return res == true;
  }

  void _expandReceipt(PaymentReview p) {
    final bytes = p.receiptBytes;
    if (bytes != null && _hasPdfHeader(bytes) && _hasPdfEof(bytes)) {
      showDialog<void>(
        context: context,
        builder: (_) => _AdminPdfDialog(
          bytes: bytes,
          fileName: p.receiptFileName,
          pdfLoader: widget.pdfLoader,
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        child: InteractiveViewer(
          child: bytes == null
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: _BrokenReceiptNotice(
                    title: 'Receipt file unavailable',
                    message:
                        'The receipt image could not be loaded. '
                        'Ask the customer to re-upload their receipt.',
                    darkSurface: true,
                  ),
                )
              : _hasPdfHeader(bytes)
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: _BrokenReceiptNotice(
                    title: 'PDF receipt is broken',
                    message:
                        'This PDF file is corrupted or incomplete. '
                        'Reject this payment or ask the customer for a new receipt.',
                    darkSurface: true,
                  ),
                )
              : Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(20),
                    child: _BrokenReceiptNotice(darkSurface: true),
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store == null ? studioRepository : _store,
      builder: (context, _) {
        final booking = _store.byRef(widget.bookingRef);
        final p = booking?.paymentFor(
          booking.balanceLocked || booking.requiresFullPayment
              ? PaymentStage.deposit
              : widget.stage,
        );
        if (booking == null || p == null) {
          return const Scaffold(
            backgroundColor: DesignTokens.background,
            body: Center(child: Text('Booking not found')),
          );
        }

        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Row(
                        children: [
                          AppBackButton(fallbackLocation: widget.backLocation),
                          const SizedBox(width: 8),
                          Text(
                            'Booking',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_banner != null) ...[
                        _Banner(text: _banner!, success: _bannerIsSuccess),
                        const SizedBox(height: 16),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Booking ref',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                Text(
                                  p.bookingRef,
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                          PaymentStatusPill(status: p.status),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _CustomerCard(payment: p, phone: booking.customerPhone),
                      const SizedBox(height: 16),
                      BookingAmendment(booking.ref, admin: true),
                      _PaymentCard(
                        booking: booking,
                        payment: p,
                        onExpandReceipt: () => _expandReceipt(p),
                      ),
                      if (booking.history.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _HistoryCard(history: booking.history),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: _buildActions(booking, p),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _complete(AdminBooking booking) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      _store.completeBooking(booking.ref, DateTime.now());
      if (widget.store == null) await studioRepository.flush();
      if (mounted) {
        setState(() {
          _banner = 'Booking completed';
          _bannerIsSuccess = true;
        });
      }
    } on DomainRuleException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StudioPersistenceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildActions(AdminBooking b, PaymentReview p) {
    final isCash = p.method == PaymentMethod.cash;
    final actionable =
        p.status == PaymentStatus.pendingVerification ||
        (isCash && p.status == PaymentStatus.unpaid);

    if (!actionable) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (b.isCompleted)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Completed',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (b.canCompleteAt(DateTime.now())) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: _isSaving ? null : () => _complete(b),
                child: const Text('Mark as Completed'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (!b.isCompleted && p.status == PaymentStatus.paid) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: _isSaving
                    ? null
                    : () => _cancelConfirmedBooking(b, p),
                style: OutlinedButton.styleFrom(
                  foregroundColor: paymentRed,
                  side: const BorderSide(color: paymentRed),
                ),
                child: const Text('Cancel confirmed booking'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(
              onPressed: () => context.go(widget.backLocation),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDADADA),
                foregroundColor: _dark,
              ),
              child: const Text(
                'Back to booking',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (p.status == PaymentStatus.pendingVerification) ...[
          SizedBox(
            width: double.infinity,
            height: 44,
            child: TextButton(
              onPressed: _isSaving ? null : () => _askForNewReceipt(p),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Ask for new receipt'),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: _isSaving ? null : () => _reject(p),
                  style: FilledButton.styleFrom(
                    backgroundColor: paymentRed,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text(
                    'Reject',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: _isSaving
                      ? null
                      : () => isCash ? _markCashPaid(p) : _approveQr(p),
                  style: FilledButton.styleFrom(
                    backgroundColor: isCash
                        ? DesignTokens.studioYellow
                        : DesignTokens.confirmedGreen,
                    foregroundColor: isCash ? _dark : Colors.white,
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          isCash ? 'Mark as paid' : 'Approve ${p.stageWord}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.success});
  final String text;
  final bool success;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: success ? DesignTokens.confirmedGreen : paymentRed,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(success ? Icons.check : Icons.close, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            // <-- add this
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({required this.payment, required this.phone});
  final String? phone;

  Future<void> _contact(BuildContext context, {required bool message}) async {
    String clean(String input) => input.replaceAll(RegExp(r'[\s().-]'), '');
    final valid = RegExp(r'^\+?[0-9]{7,15}$');
    var number = clean(phone ?? '');
    if (!valid.hasMatch(number)) {
      final form = GlobalKey<FormState>();
      final entered = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(message ? 'Message customer' : 'Call customer'),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Customer phone number',
              ),
              validator: (value) => valid.hasMatch(clean(value ?? ''))
                  ? null
                  : 'Enter a valid phone number.',
              onSaved: (value) => number = clean(value!),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                form.currentState!.save();
                Navigator.pop(dialog, number);
              },
              child: Text(message ? 'Open messages' : 'Open dialler'),
            ),
          ],
        ),
      );
      if (entered == null || !context.mounted) return;
      number = entered;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await launchUrl(Uri(scheme: message ? 'sms' : 'tel', path: number))) {
        return;
      }
    } on Exception {
      // Desktop and web hosts may have no registered phone or SMS app.
    }
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('No compatible app available. Contact $number.'),
        ),
      );
    }
  }

  final PaymentReview payment;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius + 8),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: DesignTokens.studioYellow,
            child: Text(
              payment.customerName.isEmpty
                  ? '?'
                  : payment.customerName[0].toUpperCase(),
              style: const TextStyle(
                color: _dark,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  payment.customerName,
                  style: const TextStyle(
                    color: _dark,
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
                Text(
                  payment.email,
                  style: const TextStyle(color: Colors.black45),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Call',
            onPressed: () => _contact(context, message: false),
            icon: const Icon(Icons.phone_outlined, color: _dark),
          ),
          IconButton.filledTonal(
            tooltip: 'Message',
            onPressed: () => _contact(context, message: true),
            icon: const Icon(Icons.chat_bubble_outline, color: _dark),
          ),
        ],
      ),
    );
  }
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    required this.booking,
    required this.payment,
    required this.onExpandReceipt,
  });
  final AdminBooking booking;
  final PaymentReview payment;
  final VoidCallback onExpandReceipt;

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.black54)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _dark, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  Widget _buildReceiptPreview(PaymentReview p) {
    final bytes = p.receiptBytes;
    if (bytes == null) {
      return const _BrokenReceiptNotice(
        title: 'Receipt image unavailable',
        message:
            'The receipt file is missing or could not be loaded. '
            'Ask the customer to upload a new receipt.',
      );
    }
    if (_hasPdfHeader(bytes)) {
      if (!_hasPdfEof(bytes)) {
        return const _BrokenReceiptNotice(
          title: 'PDF receipt is broken',
          message:
              'This PDF file is corrupted or incomplete. '
              'Reject this payment or ask the customer for a new receipt.',
        );
      }
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        decoration: BoxDecoration(
          color: const Color(0xFF4A4640),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.picture_as_pdf_outlined,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: 8),
            Text(
              p.receiptFileName ?? 'PDF receipt',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap to open PDF',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Image.memory(
        bytes,
        fit: BoxFit.cover,
        width: double.infinity,
        height: 240,
        errorBuilder: (_, _, _) => const _BrokenReceiptNotice(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = payment;
    final isQr = p.method == PaymentMethod.qrCode;
    final expected = !isQr && p.status == PaymentStatus.unpaid
        ? StudioRules.formatSen(booking.requiredSen(p.stage))
        : StudioRules.formatSen(StudioRules.toSen(p.amount));

    Widget? note;
    if (p.status == PaymentStatus.rejected && p.rejectionNote != null) {
      note = _NoteBox(
        text: 'Note to customer: “${p.rejectionNote}”',
        color: const Color(0xFFFDE8E6),
        textColor: paymentRed,
      );
    } else if (p.status == PaymentStatus.unpaid && !isQr) {
      final depositDue = booking.depositCashDueAt;
      final noteText = p.stage == PaymentStage.deposit
          ? (depositDue == null
                ? 'Collect $expected in cash within 24 hours.'
                : 'Collect $expected in cash by ${formatDateTime(depositDue)} (within 24 hours).')
          : 'Collect $expected in cash by ${booking.balanceDue} (1 week before the shoot).';
      note = _NoteBox(text: noteText, color: const Color(0xFFFFF4CC));
    } else if (p.status == PaymentStatus.unpaid && isQr) {
      note = const _NoteBox(
        text: 'Waiting for the customer to upload a receipt.',
        color: Color(0xFFFFF4CC),
      );
    } else if (p.status == PaymentStatus.paid &&
        !isQr &&
        p.receivedAt != null) {
      note = _NoteBox(
        text:
            'Cash received: ${formatRm(p.receivedAmount ?? p.amount)} · '
            '${formatDateTime(p.receivedAt!)}',
        color: const Color(0xFFE4F0E4),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius + 8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.stageLabel,
                  style: const TextStyle(
                    color: _dark,
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                  ),
                ),
              ),
              PaymentStatusPill(status: p.status, small: true),
            ],
          ),
          _row('Package', booking.packageName),
          _row('Shoot date', booking.dateLabel),
          if (p.stage == PaymentStage.deposit &&
              p.method == PaymentMethod.cash &&
              booking.depositCashDueAt != null)
            _row('Deposit due', formatDateTime(booking.depositCashDueAt!))
          else if (p.stage == PaymentStage.balance ||
              !booking.requiresFullPayment)
            _row('Balance due', booking.balanceDue),
          _row('Method', p.methodLabel),
          _row('Expected', expected),
          if (p.receivedAmount != null)
            _row(
              'Paid',
              StudioRules.formatSen(StudioRules.toSen(p.receivedAmount!)),
            ),
          if (isQr && p.receiptUploadedAt != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Receipt uploaded',
                        style: TextStyle(
                          color: _dark,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        formatDateTime(p.receiptUploadedAt!),
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: onExpandReceipt,
                  style: TextButton.styleFrom(foregroundColor: _dark),
                  icon: const Icon(Icons.zoom_in),
                  label: const Text('Expand'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: onExpandReceipt,
              child: _buildReceiptPreview(p),
            ),
          ],
          if (note != null) ...[const SizedBox(height: 14), note],
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.history});

  final List<BookingHistoryEntry> history;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius + 8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'History',
            style: TextStyle(
              color: _dark,
              fontWeight: FontWeight.w900,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 10),
          for (final entry in history.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Icon(Icons.circle, size: 8, color: _dark),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${entry.action} · ${entry.actor}',
                          style: const TextStyle(
                            color: _dark,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          formatDateTime(entry.timestamp),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                        if (entry.note != null && entry.note!.isNotEmpty)
                          Text(
                            entry.note!,
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({
    required this.text,
    required this.color,
    this.textColor = Colors.black87,
  });

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 20, color: textColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: textColor)),
          ),
        ],
      ),
    );
  }
}

/// Asks the admin why a confirmed booking is being cancelled. It owns its
/// text field, so the field is only thrown away once the dialog has fully
/// closed.
class _CancelReasonDialog extends StatefulWidget {
  const _CancelReasonDialog({required this.title});

  final String title;

  @override
  State<_CancelReasonDialog> createState() => _CancelReasonDialogState();
}

class _CancelReasonDialogState extends State<_CancelReasonDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      title: Text(
        widget.title,
        style: const TextStyle(color: _dark, fontWeight: FontWeight.bold),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This frees the date on the studio calendar.',
            style: TextStyle(color: Colors.black87),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonCtrl,
            style: const TextStyle(color: _dark),
            decoration: const InputDecoration(
              labelText: 'Cancellation reason (required)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep booking'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: paymentRed,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            final r = _reasonCtrl.text.trim();
            if (r.isEmpty) return;
            Navigator.of(context).pop(r);
          },
          child: const Text('Cancel booking'),
        ),
      ],
    );
  }
}

bool _hasPdfHeader(Uint8List bytes) =>
    bytes.length >= 5 &&
    bytes[0] == 0x25 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x44 &&
    bytes[3] == 0x46 &&
    bytes[4] == 0x2D;

bool _hasPdfEof(Uint8List bytes) {
  const marker = [0x25, 0x25, 0x45, 0x4F, 0x46]; // %%EOF
  final start = bytes.length > 1024 ? bytes.length - 1024 : 0;
  for (var i = bytes.length - marker.length; i >= start; i--) {
    var match = true;
    for (var j = 0; j < marker.length; j++) {
      if (bytes[i + j] != marker[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

class _BrokenReceiptNotice extends StatelessWidget {
  const _BrokenReceiptNotice({
    this.title = 'Receipt image is broken',
    this.message =
        'This uploaded receipt is corrupted or unreadable. '
        'Reject this payment or ask the customer for a new receipt.',
    this.darkSurface = false,
  });

  final String title;
  final String message;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    final bg = darkSurface ? const Color(0xFF3A1D1B) : const Color(0xFFFDE8E6);
    final fg = darkSurface ? const Color(0xFFFFB4AE) : paymentRed;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: paymentRed.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: fg, size: 44),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: darkSurface ? Colors.white70 : Colors.black87,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminPdfDialog extends StatefulWidget {
  const _AdminPdfDialog({
    required this.bytes,
    this.fileName,
    required this.pdfLoader,
  });

  final Future<PdfDocument> Function(Uint8List) pdfLoader;

  final Uint8List bytes;
  final String? fileName;

  @override
  State<_AdminPdfDialog> createState() => _AdminPdfDialogState();
}

class _AdminPdfDialogState extends State<_AdminPdfDialog> {
  late final PdfController _controller = PdfController(
    document: widget.pdfLoader(widget.bytes),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: DesignTokens.background,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.fileName ?? 'Receipt PDF',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PdfView(
                controller: _controller,
                builders: PdfViewBuilders<DefaultBuilderOptions>(
                  options: const DefaultBuilderOptions(),
                  documentLoaderBuilder: (_) =>
                      const Center(child: CircularProgressIndicator()),
                  errorBuilder: (_, _) => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: _BrokenReceiptNotice(
                        title: 'PDF receipt is broken',
                        message:
                            'This PDF file is corrupted and could not be opened. '
                            'Reject this payment or ask the customer for a new receipt.',
                        darkSurface: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
