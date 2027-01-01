import '../booking_amendment.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/domain/studio_rules.dart';
import '../../theme/design_tokens.dart';
import '../admin/models/admin_booking.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

const _ink = DesignTokens.cardText;
const _grey = Color(0xFF565656);
const _rule = Divider(height: 32, color: Color(0xFFDDDDDD));

/// Both variants use the current payment stage from the admin's booking.
class RejectedBookingDetails extends StatelessWidget {
  const RejectedBookingDetails({
    super.key,
    required this.booking,
    required this.mine,
    required this.onReupload,
    required this.onSwitchToCash,
    required this.onCancel,
    required this.receiptPdfDocumentLoader,
  });

  final AdminBooking booking;
  final MyBooking mine;
  final VoidCallback? onReupload;
  final VoidCallback? onSwitchToCash;
  final VoidCallback onCancel;
  final CustomerReceiptPdfLoader? receiptPdfDocumentLoader;

  Future<void> _openMap(BuildContext context) async {
    final query =
        mine.locationLatitude != null && mine.locationLongitude != null
        ? '${mine.locationLatitude},${mine.locationLongitude}'
        : mine.location.trim();
    final url = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
    try {
      if (await launchUrl(url, webOnlyWindowName: '_blank')) return;
    } catch (_) {
      // A device without a map handler can still copy the destination.
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Copy this location into your map app'),
        content: SelectableText(query),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final payment = customerPayment(booking);
    final cash = payment.method == PaymentMethod.cash;
    final note = payment.rejectionNote?.trim() ?? '';
    final deadline = booking.reuploadDueAt;
    final deposit = payment.stage == PaymentStage.deposit;
    final due = deposit ? booking.cashDepositDeadline : booking.balanceDueAt;
    final rejectedAt = (booking.latestRejectedAt ?? DateTime.now()).toLocal();
    final overdue =
        cash &&
        due != null &&
        (deposit
            ? rejectedAt.isAfter(due)
            : DateUtils.dateOnly(rejectedAt).isAfter(DateUtils.dateOnly(due)));
    final date = due == null
        ? ''
        : deposit
        ? formatDateTime(due.toLocal())
        : '${dayLabel(due)} ${due.year}';
    final reason = cash
        ? overdue
              ? 'The studio did not receive your cash payment by $date.'
              : 'The studio rejected your cash payment.'
        : note.isEmpty
        ? 'The studio could not verify your receipt.'
        : note;
    final instructions = cash
        ? 'Your booking was rejected and the slot released.'
        : deadline == null
        ? 'Upload a new receipt or switch to cash within 24 hours.'
        : 'Upload a new receipt or switch to cash by ${formatDateTime(deadline.toLocal())}.';
    final cashAction = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: DesignTokens.studioYellow,
        foregroundColor: _ink,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      ),
      icon: const Icon(Icons.calendar_month_outlined),
      label: const Text('Make new booking', textAlign: TextAlign.center),
      onPressed: () => context.go('/customer/booking'),
    );
    final noticeRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CircleAvatar(
          radius: 24,
          backgroundColor: Color(0xFFFFE6E3),
          child: Icon(Icons.error_outline, color: customerRed, size: 30),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                cash
                    ? overdue
                          ? 'Cash payment overdue'
                          : 'Cash payment rejected'
                    : 'Receipt rejected',
                style: const TextStyle(
                  color: Color(0xFFA31612),
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(reason, style: const TextStyle(color: _ink, fontSize: 16)),
              if (cash &&
                  note.isNotEmpty &&
                  note != 'The studio did not receive your cash payment.' &&
                  !note.toLowerCase().contains('upload'))
                Text(
                  'Studio note: $note',
                  style: const TextStyle(color: _grey),
                ),
              const SizedBox(height: 4),
              Text(
                instructions,
                style: const TextStyle(color: _grey, fontSize: 14),
              ),
            ],
          ),
        ),
      ],
    );
    final location = mine.location.trim();
    final hasPin =
        mine.locationLatitude != null && mine.locationLongitude != null;
    return CustomerPage(
      title: 'Booking details',
      children: [
        BookingAmendment(mine.ref),
        WhiteCard(
          child: cash
              ? _AdaptivePair(first: noticeRow, second: cashAction)
              : noticeRow,
        ),
        const SizedBox(height: 16),
        WhiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AdaptivePair(
                first: Text(
                  booking.packageName,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                second: Text(
                  mine.ref,
                  style: const TextStyle(
                    color: _grey,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              _rule,
              _Detail(
                Icons.calendar_today_outlined,
                'Date',
                '${dayLabel(mine.when)} ${mine.when.year}',
              ),
              _Detail(Icons.schedule, 'Time', timeLabel(mine.when)),
              if (location.isNotEmpty || hasPin)
                _Detail(
                  Icons.location_on_outlined,
                  'Location',
                  location,
                  link: TextButton(
                    style: TextButton.styleFrom(foregroundColor: _ink),
                    onPressed: () => _openMap(context),
                    child: const Text(
                      'View map',
                      style: TextStyle(decoration: TextDecoration.underline),
                    ),
                  ),
                ),
              if (mine.note?.trim().isNotEmpty == true)
                _Detail(Icons.notes, 'Special request', mine.note!),
              _rule,
              _Detail(
                Icons.account_balance_wallet_outlined,
                'Payment method',
                payment.methodLabel,
              ),
              if (!booking.requiresFullPayment)
                _Detail(
                  Icons.receipt_long_outlined,
                  payment.stageLabel,
                  StudioRules.formatSen(StudioRules.toSen(payment.amount)),
                ),
              _Detail(
                Icons.toll_outlined,
                'Booking total',
                StudioRules.formatSen(StudioRules.toSen(booking.total)),
                total: true,
              ),
              for (final receipt in [payment, if (!deposit) booking.deposit])
                if (receipt.receiptBytes != null ||
                    receipt.receiptStoragePath != null ||
                    receipt.receiptFileName != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: _ink),
                    onPressed: () => showCustomerReceiptPreview(
                      context,
                      receipt,
                      pdfDocumentLoader: receiptPdfDocumentLoader,
                    ),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: Text(
                      receipt == payment
                          ? 'View uploaded receipt'
                          : 'View deposit receipt',
                    ),
                  ),
            ],
          ),
        ),
        if (!cash) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: onReupload,
              style: FilledButton.styleFrom(
                backgroundColor: DesignTokens.studioYellow,
                foregroundColor: _ink,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text(
                'Re-upload receipt',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: OutlinedButton.icon(
              onPressed: onSwitchToCash,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.payments_outlined),
              label: const Text(
                'Switch to cash',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: onCancel,
              style: FilledButton.styleFrom(
                backgroundColor: customerRed,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Cancel booking',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AdaptivePair extends StatelessWidget {
  const _AdaptivePair({required this.first, required this.second});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth <
          650 * MediaQuery.textScalerOf(context).scale(1)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 12), second],
        );
      }
      return Row(
        children: [
          Expanded(child: first),
          const SizedBox(width: 24),
          second,
        ],
      );
    },
  );
}

class _Detail extends StatelessWidget {
  const _Detail(
    this.icon,
    this.label,
    this.value, {
    this.link,
    this.total = false,
  });
  final IconData icon;
  final String label;
  final String value;
  final Widget? link;
  final bool total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: _ink),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow =
                  constraints.maxWidth <
                  420 * MediaQuery.textScalerOf(context).scale(1);
              final name = Text(
                label,
                style: const TextStyle(color: _grey, fontSize: 16),
              );
              final content = Wrap(
                alignment: narrow ? WrapAlignment.start : WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  if (value.isNotEmpty)
                    Text(
                      value,
                      textAlign: narrow ? TextAlign.start : TextAlign.end,
                      style: TextStyle(
                        color: _ink,
                        fontSize: total ? 24 : 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ?link,
                ],
              );
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, content],
                );
              }
              return Row(
                children: [
                  name,
                  const SizedBox(width: 16),
                  Expanded(child: content),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
