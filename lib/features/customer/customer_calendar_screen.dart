import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

final _defaultBlocked = {DateTime(2026, 12, 25), DateTime(2026, 12, 26)};

enum _View { month, week, day }

class CustomerCalendarScreen extends StatefulWidget {
  CustomerCalendarScreen({
    super.key,
    DateTime? initialDate,
    Set<DateTime>? blockedDays,
    this.store,
    this.hideBookings = false,
    this.onSeeDetails,
  }) : _useRepositoryAvailability = blockedDays == null && store == null,
       initialDate = initialDate ?? DateTime.now(),
       blockedDays = blockedDays ?? _defaultBlocked;

  final bool _useRepositoryAvailability;
  final DateTime initialDate;
  final Set<DateTime> blockedDays;
  final MyBookingStore? store;

  /// true for guests (not signed in): shows an empty calendar.
  final bool hideBookings;
  final ValueChanged<String>? onSeeDetails;

  @override
  State<CustomerCalendarScreen> createState() => _CustomerCalendarScreenState();
}

class _CustomerCalendarScreenState extends State<CustomerCalendarScreen> {
  _View _view = _View.month;
  late DateTime _selected = widget.initialDate;
  late DateTime _month = DateTime(_selected.year, _selected.month);

  MyBookingStore get _store => widget.store ?? myBookingStore;

  List<MyBooking> _on(DateTime d) => widget.hideBookings
      ? const []
      : _store.on(d).where((booking) {
          final status = _statusOf(booking);
          return status != CustomerStatus.cancelled &&
              status != CustomerStatus.rejected;
        }).toList();

  CustomerStatus _statusOf(MyBooking b) {
    final a = _store.paymentsOf(b.ref);
    return a == null ? CustomerStatus.paymentDue : customerStatus(a);
  }

  bool _blocked(DateTime d) => widget._useRepositoryAvailability
      ? studioRepository.isBlocked(d)
      : widget.blockedDays.any((b) => sameDay(b, d));

  bool _busy(DateTime d) => widget._useRepositoryAvailability
      ? studioRepository.isBusy(d)
      : _on(d).isNotEmpty;

  void _select(DateTime d) => setState(() {
    _selected = d;
    _month = DateTime(d.year, d.month);
  });

  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    setState(() {
      _month = next;
      _selected = next;
    });
  }

  void _shiftDays(int days) => _select(_selected.add(Duration(days: days)));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget._useRepositoryAvailability ? studioRepository : _store,
      builder: (context, _) => Scaffold(
        backgroundColor: DesignTokens.background,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const ScreenHeader(
                    title: 'Calendar',
                    fallbackLocation: '/customer/home',
                  ),
                  const SizedBox(height: 20),
                  _Switcher(
                    view: _view,
                    onChanged: (v) => setState(() => _view = v),
                  ),
                  const SizedBox(height: 20),
                  switch (_view) {
                    _View.month => _month_(),
                    _View.week => _week(),
                    _View.day => _day(),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _month_() {
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = DateTime(_month.year, _month.month, 1).weekday - 1;
    final cells = <DateTime?>[
      for (var i = 0; i < leading; i++) null,
      for (var d = 1; d <= daysInMonth; d++)
        DateTime(_month.year, _month.month, d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WhiteCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        '${_monthNames[_month.month - 1]} ${_month.year}',
                        style: const TextStyle(
                          color: DesignTokens.cardText,
                          fontWeight: FontWeight.w900,
                          fontSize: 24,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(
                      Icons.chevron_left,
                      color: DesignTokens.cardText,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(
                      Icons.chevron_right,
                      color: DesignTokens.cardText,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  for (final d in const [
                    'Mo',
                    'Tu',
                    'We',
                    'Th',
                    'Fr',
                    'Sa',
                    'Su',
                  ])
                    Expanded(
                      child: Center(
                        child: Text(
                          d,
                          style: const TextStyle(
                            color: mutedText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (var r = 0; r < cells.length ~/ 7; r++)
                Row(
                  children: [
                    for (var c = 0; c < 7; c++)
                      Expanded(child: _cell(cells[r * 7 + c])),
                  ],
                ),
              const SizedBox(height: 12),
              const Wrap(
                spacing: 18,
                runSpacing: 8,
                children: [
                  _Legend(color: DesignTokens.studioYellow, label: 'Today'),
                  _Legend(color: DesignTokens.confirmedGreen, label: 'Booked'),
                  _Legend(color: customerRed, label: 'Action'),
                  _Legend(color: Color(0xFFD9D9D9), label: 'Blocked'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _section(_selected),
      ],
    );
  }

  Widget _cell(DateTime? date) {
    if (date == null) return const SizedBox(height: 62);
    final items = _on(date);
    final hasAction = items.any(
      (b) => _statusOf(b) != CustomerStatus.confirmed,
    );
    final dot = items.isEmpty
        ? null
        : hasAction
        ? customerRed
        : DesignTokens.confirmedGreen;
    final selected = sameDay(date, _selected);
    final today = sameDay(date, DateTime.now());
    final blocked = _blocked(date) || _busy(date);

    return InkWell(
      onTap: () => _select(date),
      customBorder: const CircleBorder(),
      child: SizedBox(
        height: 62,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? DesignTokens.studioYellow
                    : blocked
                    ? const Color(0xFFD9D9D9)
                    : Colors.transparent,
                border: today && !selected
                    ? Border.all(color: DesignTokens.studioYellow, width: 2)
                    : null,
              ),
              child: Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: blocked && !selected
                      ? mutedText
                      : DesignTokens.cardText,
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 7,
              child: dot == null
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox(width: 7, height: 7),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(DateTime date, {bool compact = false}) {
    final items = _on(date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          dayLabel(date),
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
            fontSize: compact ? 18 : 26,
          ),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          WhiteCard(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                const Icon(
                  Icons.coffee_outlined,
                  size: 48,
                  color: Color(0xFF8A8A8A),
                ),
                const SizedBox(height: 8),
                Text(
                  _blocked(date)
                      ? 'The studio is closed'
                      : _busy(date)
                      ? 'The photographer is busy'
                      : 'Nothing is scheduled today',
                  style: const TextStyle(color: mutedText, fontSize: 18),
                ),
              ],
            ),
          )
        else
          for (final b in items) ...[
            _SessionCard(
              booking: b,
              packageName:
                  _store.paymentsOf(b.ref)?.packageName ?? 'Photo session',
              status: _statusOf(b),
              onTap: () => widget.onSeeDetails?.call(b.ref),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _week() {
    final monday = DateTime(
      _selected.year,
      _selected.month,
      _selected.day - (_selected.weekday - 1),
    );
    final sunday = monday.add(const Duration(days: 6));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Range(
          title:
              '${monday.day} ${shortMonth(monday)} – ${sunday.day} ${shortMonth(sunday)} ${sunday.year}',
          onPrev: () => _shiftDays(-7),
          onNext: () => _shiftDays(7),
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < 7; i++) ...[
          _section(monday.add(Duration(days: i)), compact: true),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _day() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Range(
        title: '${dayLabel(_selected)} ${_selected.year}',
        onPrev: () => _shiftDays(-1),
        onNext: () => _shiftDays(1),
      ),
      const SizedBox(height: 16),
      _section(_selected),
    ],
  );
}

class _Switcher extends StatelessWidget {
  const _Switcher({required this.view, required this.onChanged});
  final _View view;
  final ValueChanged<_View> onChanged;

  @override
  Widget build(BuildContext context) {
    const labels = {_View.month: 'Month', _View.week: 'Week', _View.day: 'Day'};
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFF48453F),
        borderRadius: BorderRadius.circular(40),
      ),
      child: Row(
        children: [
          for (final e in labels.entries)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(e.key),
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: view == e.key
                        ? DesignTokens.studioYellow
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(32),
                  ),
                  child: Text(
                    e.value,
                    style: TextStyle(
                      color: view == e.key
                          ? DesignTokens.cardText
                          : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Range extends StatelessWidget {
  const _Range({
    required this.title,
    required this.onPrev,
    required this.onNext,
  });
  final String title;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous',
          onPressed: onPrev,
          icon: const Icon(Icons.chevron_left, color: Colors.white),
        ),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          tooltip: 'Next',
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right, color: Colors.white),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: mutedText)),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.booking,
    required this.packageName,
    required this.status,
    required this.onTap,
  });

  final MyBooking booking;
  final String packageName;
  final CustomerStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return WhiteCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          DateBadge(date: booking.when),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  packageName,
                  style: const TextStyle(
                    color: DesignTokens.cardText,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                  ),
                ),
                Text(
                  '${weekdayShort(booking.when)} · ${timeLabel(booking.when)} · ${booking.location}',
                  style: const TextStyle(color: mutedText),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              CustomerStatusPill(status: status),
              TextButton.icon(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  foregroundColor: mutedText,
                  visualDensity: VisualDensity.compact,
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right, size: 20),
                label: const Text('See details'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
