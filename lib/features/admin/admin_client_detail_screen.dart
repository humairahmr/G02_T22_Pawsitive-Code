import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import 'history_controls.dart';
import '../customer/models/my_booking.dart';
import 'models/admin_booking.dart';
import 'models/payment_review.dart';

@immutable
class ClientSession {
  const ClientSession({
    required this.title,
    required this.when,
    required this.completed,
    this.note,
    this.hasReceipt = false,
    this.bookingRef,
    this.statusLabel,
    this.statusColor,
  });

  final String title;
  final String when;
  final bool completed;
  final String? note;
  final bool hasReceipt;
  final String? bookingRef;
  final String? statusLabel;
  final Color? statusColor;
}

@immutable
class ClientReview {
  const ClientReview({
    required this.session,
    required this.when,
    required this.rating,
    required this.text,
    required this.isPublic,
  });

  final String session;
  final String when;
  final int rating;
  final String text;
  final bool isPublic;
}

@immutable
class ClientDetail {
  const ClientDetail({
    required this.name,
    required this.since,
    required this.phone,
    required this.email,
    required this.sessions,
    this.review,
  });

  final String name;
  final String since;
  final String phone;
  final String email;
  final List<ClientSession> sessions;
  final ClientReview? review;
}

/// Kept only for legacy tests; live screens load dynamically from bookings.
ClientDetail sampleClientDetail(String name) => ClientDetail(
  name: name,
  since: 'Aug 2026',
  phone: '+60 xx-xxxxxx',
  email: 'xxxxx@gmail.com',
  sessions: const [
    ClientSession(
      title: 'Wedding Photo',
      when: 'Sat · 16:30 · Studio',
      completed: false,
      note: 'FYI, I will bring along my 6 family members',
      hasReceipt: true,
    ),
    ClientSession(
      title: 'Graduation Photo',
      when: 'Sat · 13:30 · Studio',
      completed: true,
    ),
  ],
  review: const ClientReview(
    session: 'Wedding Photo',
    when: 'Sat · 16:30 · Studio',
    rating: 5,
    text: 'Calm, kind and so easy to work with. We loved every photo.',
    isPublic: true,
  ),
);

class AdminClientDetailScreen extends StatefulWidget {
  const AdminClientDetailScreen({
    super.key,
    required this.name,
    this.customerUid,
    this.detail,
    this.onReply,
  });

  final String name;
  final ClientDetail? detail;
  final String? customerUid;
  final VoidCallback? onReply;

  @override
  State<AdminClientDetailScreen> createState() =>
      _AdminClientDetailScreenState();
}

class _AdminClientDetailScreenState extends State<AdminClientDetailScreen> {
  late final _first = widget.customerUid == null
      ? null
      : studioRepository.firstBookingDate?.call(widget.customerUid!);
  late bool _public = widget.detail?.review?.isPublic ?? false;

  bool _hasReceipt(PaymentReview payment) =>
      payment.receiptBytes != null ||
      payment.receiptStoragePath != null ||
      payment.receiptFileName != null;

  ClientDetail _detailFromBookings(List<AdminBooking> clientBookings) {
    final sorted = [...clientBookings]
      ..sort((a, b) {
        final first = a.sessionDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final second = b.sessionDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        return second.compareTo(first);
      });

    DateTime? earliest;
    var phone = '';
    var email = '';
    for (final b in sorted) {
      final candidate = b.bookedAt ?? b.sessionDate;
      if (candidate != null &&
          (earliest == null || candidate.isBefore(earliest))) {
        earliest = candidate;
      }
      if (phone.isEmpty && (b.customerPhone?.trim().isNotEmpty ?? false)) {
        phone = b.customerPhone!.trim();
      }
      if (email.isEmpty) {
        final depEmail = b.deposit.email.trim();
        final balEmail = b.balance.email.trim();
        email = depEmail.isNotEmpty ? depEmail : balEmail;
      }
    }

    final sessions = sorted.map((b) {
      final mine = studioRepository.customerBookings.studioBookingByRef(b.ref);
      final location = mine?.location.trim() ?? '';
      final when = mine == null
          ? b.dateLabel
          : [
              '${dayLabel(mine.when)} ${mine.when.year}',
              timeLabel(mine.when),
              if (location.isNotEmpty) location,
            ].join(' · ');
      final (label, color) = b.isCompleted
          ? ('Completed', const Color(0xFFB0B0B0))
          : switch (customerStatus(b)) {
              CustomerStatus.confirmed => (
                'Confirmed',
                DesignTokens.confirmedGreen,
              ),
              CustomerStatus.pendingVerification => (
                'Pending verification',
                DesignTokens.studioYellow,
              ),
              CustomerStatus.paymentDue => (
                'Payment due',
                const Color(0xFFC0392B),
              ),
              CustomerStatus.rejected => ('Rejected', const Color(0xFFC0392B)),
              CustomerStatus.cancelled => (
                'Cancelled',
                const Color(0xFF757575),
              ),
            };
      final rawNote = mine?.note?.trim();
      return ClientSession(
        title: b.packageName,
        when: when,
        completed: b.isCompleted,
        note: (rawNote != null && rawNote.isNotEmpty) ? rawNote : null,
        hasReceipt: _hasReceipt(b.deposit) || _hasReceipt(b.balance),
        bookingRef: b.ref,
        statusLabel: label,
        statusColor: color,
      );
    }).toList();

    return ClientDetail(
      name: sorted.isNotEmpty ? sorted.first.customerName : widget.name,
      since: earliest == null ? '' : '${shortMonth(earliest)} ${earliest.year}',
      phone: phone,
      email: email,
      sessions: sessions,
    );
  }

  Future<void> _launchContact(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No app can open this contact link.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the contact app.')),
        );
      }
    }
  }

  void _missingContact(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('No $label provided by this customer.')),
    );
  }

  Future<void> _recordManualPayment(AdminBooking b) async {
    final amountCtrl = TextEditingController(
      text: b.current.amount.toStringAsFixed(0),
    );
    final amount = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          'Record ${b.current.stageWord} payment',
          style: const TextStyle(
            color: DesignTokens.cardText,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: TextField(
          controller: amountCtrl,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: DesignTokens.cardText),
          decoration: const InputDecoration(
            labelText: 'Amount received (RM)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: DesignTokens.studioYellow,
              foregroundColor: DesignTokens.cardText,
            ),
            onPressed: () {
              final v = double.tryParse(amountCtrl.text.trim());
              if (v == null || v <= 0) return;
              Navigator.of(ctx).pop(v);
            },
            child: const Text('Record payment'),
          ),
        ],
      ),
    );
    amountCtrl.dispose();
    if (amount == null || !mounted) return;
    await studioRepository.recordManualPayment(
      bookingRef: b.ref,
      stage: b.current.stage,
      amount: amount,
      receivedAt: DateTime.now(),
      actor: 'Admin',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recorded ${formatRm(amount)} for ${b.ref}.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studioRepository,
      builder: (context, _) {
        final now = DateTime.now();
        final targetName = (widget.detail?.name ?? widget.name)
            .trim()
            .toLowerCase();
        final clientBookings = studioRepository.bookings.bookings
            .where(
              (b) => widget.customerUid != null
                  ? b.customerUid == widget.customerUid
                  : b.customerName.trim().toLowerCase() == targetName,
            )
            .toList();
        final d = widget.detail ?? _detailFromBookings(clientBookings);
        final review = d.review;
        final overdue = clientBookings
            .where(
              (b) => b.isDepositCashOverdueAt(now) || b.isBalanceOverdueAt(now),
            )
            .toList();
        final phoneDigits = d.phone.replaceAll(RegExp(r'[^0-9]'), '');

        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const ScreenHeader(
                  title: 'Client Details',
                  fallbackLocation: '/admin/customers',
                ),
                if (overdue.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  for (final b in overdue) ...[
                    _OverdueWarningCard(
                      booking: b,
                      withinSevenDays:
                          b.sessionDate != null &&
                          StudioRules.isWithinSevenDays(
                            b.sessionDate!,
                            now: now,
                          ),
                      onSendReminder: () async {
                        await studioRepository.sendPaymentReminder(b.ref);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Reminder sent for ${b.ref} (${b.current.stageWord}).',
                              ),
                            ),
                          );
                        }
                      },
                      onRecordPayment: () => _recordManualPayment(b),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 46,
                      backgroundColor: DesignTokens.studioYellow,
                      child: Text(
                        d.name.isEmpty ? '?' : d.name[0].toUpperCase(),
                        style: const TextStyle(
                          color: DesignTokens.cardText,
                          fontWeight: FontWeight.bold,
                          fontSize: 32,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.name,
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          if (_first != null)
                            FutureBuilder<DateTime?>(
                              future: _first,
                              builder: (context, snapshot) {
                                final date = snapshot.data;
                                if (snapshot.connectionState !=
                                    ConnectionState.done) {
                                  return const Text('Checking first booking…');
                                }
                                if (date == null) {
                                  return const Text(
                                    'First booking date unavailable',
                                  );
                                }
                                return Text(
                                  'Customer since ${shortMonth(date)} ${date.year}',
                                );
                              },
                            )
                          else if (d.since.isNotEmpty)
                            Text('Customer since ${d.since}'),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    _ActionTile(
                      icon: Icons.phone,
                      label: 'Call',
                      onTap: () {
                        if (phoneDigits.isEmpty) {
                          _missingContact('phone number');
                          return;
                        }
                        _launchContact(
                          Uri(
                            scheme: 'tel',
                            path: d.phone.replaceAll(RegExp(r'[\s-]'), ''),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 12),
                    _ActionTile(
                      icon: Icons.chat_bubble,
                      label: 'Message',
                      onTap: () {
                        if (phoneDigits.isEmpty) {
                          _missingContact('phone number');
                          return;
                        }
                        _launchContact(Uri.parse('https://wa.me/$phoneDigits'));
                      },
                    ),
                    const SizedBox(width: 12),
                    _ActionTile(
                      icon: Icons.email,
                      label: 'Email',
                      onTap: () {
                        if (d.email.trim().isEmpty) {
                          _missingContact('email address');
                          return;
                        }
                        _launchContact(
                          Uri(scheme: 'mailto', path: d.email.trim()),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: _cardDecoration,
                  child: Column(
                    children: [
                      _InfoRow(
                        label: 'Phone',
                        value: d.phone.isEmpty ? 'Not provided' : d.phone,
                      ),
                      const SizedBox(height: 12),
                      _InfoRow(
                        label: 'Email',
                        value: d.email.isEmpty ? 'Not provided' : d.email,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'History',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                if (widget.detail == null)
                  HistoryControls(
                    key: ValueKey(widget.customerUid),
                    uid: widget.customerUid,
                  ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  decoration: _cardDecoration,
                  child: d.sessions.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'No bookings yet.',
                            style: TextStyle(color: Color(0xFF858585)),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < d.sessions.length; i++) ...[
                              _SessionTile(
                                session: d.sessions[i],
                                onReceipt: () {
                                  final ref =
                                      d.sessions[i].bookingRef ??
                                      (clientBookings.isNotEmpty
                                          ? clientBookings.first.ref
                                          : null);
                                  if (ref != null) {
                                    context.push('/admin/bookings/$ref');
                                  }
                                },
                              ),
                              if (i < d.sessions.length - 1)
                                const Divider(
                                  height: 1,
                                  color: Color(0xFFE0E0E0),
                                ),
                            ],
                          ],
                        ),
                ),
                if (review != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: _cardDecoration,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    review.session,
                                    style: const TextStyle(
                                      color: DesignTokens.cardText,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 20,
                                    ),
                                  ),
                                  Text(
                                    review.when,
                                    style: const TextStyle(
                                      color: Color(0xFF858585),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var i = 1; i <= 5; i++)
                                      Icon(
                                        Icons.star,
                                        size: 20,
                                        color: i <= review.rating
                                            ? DesignTokens.studioYellow
                                            : const Color(0xFFBDBDBD),
                                      ),
                                  ],
                                ),
                                Text(
                                  'Rated ${review.rating}.0/5.0 by users',
                                  style: const TextStyle(
                                    color: Color(0xFF757575),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '"${review.text}"',
                          style: const TextStyle(
                            color: DesignTokens.cardText,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Divider(
                          height: 1,
                          color: DesignTokens.studioYellow,
                        ),
                        Row(
                          children: [
                            TextButton.icon(
                              onPressed: widget.onReply,
                              style: TextButton.styleFrom(
                                foregroundColor: DesignTokens.cardText,
                                padding: EdgeInsets.zero,
                              ),
                              icon: const Icon(Icons.reply, size: 18),
                              label: const Text('Reply'),
                            ),
                            const Spacer(),
                            const Text(
                              'Show on public profile',
                              style: TextStyle(
                                color: Color(0xFF858585),
                                fontSize: 12,
                              ),
                            ),
                            Switch.adaptive(
                              value: _public,
                              onChanged: (v) => setState(() => _public = v),
                              activeTrackColor: DesignTokens.studioYellow,
                              activeThumbColor: Colors.white,
                              inactiveTrackColor: const Color(0xFFB0B0B0),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OverdueWarningCard extends StatelessWidget {
  const _OverdueWarningCard({
    required this.booking,
    required this.withinSevenDays,
    required this.onSendReminder,
    required this.onRecordPayment,
  });

  final AdminBooking booking;
  final bool withinSevenDays;
  final VoidCallback onSendReminder;
  final VoidCallback onRecordPayment;

  @override
  Widget build(BuildContext context) {
    final depositDue = booking.depositCashDueAt;
    final dueLabel =
        booking.current.stage == PaymentStage.deposit && depositDue != null
        ? formatDateTime(depositDue)
        : booking.balanceDue;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF9B2C1F),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  withinSevenDays
                      ? 'Overdue · Shoot within 7 days (Hold the date)'
                      : 'Payment overdue (${booking.ref})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${booking.current.stageLabel} of ${formatRm(booking.current.amount)} was due $dueLabel.',
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: onSendReminder,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF9B2C1F),
                ),
                child: const Text('Send reminder'),
              ),
              OutlinedButton(
                onPressed: onRecordPayment,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                ),
                child: const Text('Record payment manually'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

final _cardDecoration = BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(28),
);

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              children: [
                Icon(icon, color: DesignTokens.studioYellow, size: 30),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: DesignTokens.cardText,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFF858585))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.onReceipt});

  final ClientSession session;
  final VoidCallback onReceipt;

  @override
  Widget build(BuildContext context) {
    final pillColor =
        session.statusColor ??
        (session.completed
            ? const Color(0xFFB0B0B0)
            : DesignTokens.confirmedGreen);
    final pillLabel =
        session.statusLabel ?? (session.completed ? 'Completed' : 'Confirmed');
    final pillTextColor = pillColor == DesignTokens.studioYellow
        ? DesignTokens.cardText
        : Colors.white;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.title,
                      style: const TextStyle(
                        color: DesignTokens.cardText,
                        fontWeight: FontWeight.w600,
                        fontSize: 20,
                      ),
                    ),
                    if (session.bookingRef != null) Text(session.bookingRef!),
                    Text(
                      session.when,
                      style: const TextStyle(color: Color(0xFF858585)),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: pillColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  pillLabel,
                  style: TextStyle(
                    color: pillTextColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (session.note != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F1F1),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Private notes',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    session.note!,
                    style: const TextStyle(
                      color: DesignTokens.cardText,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (session.hasReceipt)
            InkWell(
              onTap: onReceipt,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Icon(Icons.download_outlined, color: Color(0xFF858585)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'View uploaded receipt',
                        style: TextStyle(color: Color(0xFF858585)),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: Color(0xFF858585)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
