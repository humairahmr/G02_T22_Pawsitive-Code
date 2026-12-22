import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import 'admin_working_hours_screen.dart';
import 'models/admin_booking.dart';
import 'models/payment_review.dart';

enum ScheduleStatus {
  confirmed,
  unpaid,
  pendingVerification,
  rejected,
  cancelled,
}

ScheduleStatus _scheduleStatusFromPayment(PaymentStatus status) {
  return switch (status) {
    PaymentStatus.paid => ScheduleStatus.confirmed,
    PaymentStatus.pendingVerification => ScheduleStatus.pendingVerification,
    PaymentStatus.unpaid => ScheduleStatus.unpaid,
    PaymentStatus.rejected => ScheduleStatus.rejected,
    PaymentStatus.cancelled => ScheduleStatus.cancelled,
  };
}

@immutable
class ScheduleEntry {
  const ScheduleEntry({
    required this.date,
    required this.sessionType,
    required this.client,
    required this.photographer,
    required this.status,
    this.time,
    this.bookingRef,
  });

  final DateTime date;
  final String? time; // e.g. '08:00 AM'. Null for "action" items.
  final String sessionType;
  final String client;
  final String photographer;
  final ScheduleStatus status;
  final String? bookingRef;

  bool get needsAction =>
      status == ScheduleStatus.unpaid ||
      status == ScheduleStatus.pendingVerification ||
      status == ScheduleStatus.rejected;

  ScheduleEntry copyWith({ScheduleStatus? status}) {
    return ScheduleEntry(
      date: date,
      time: time,
      sessionType: sessionType,
      client: client,
      photographer: photographer,
      status: status ?? this.status,
      bookingRef: bookingRef,
    );
  }
}

/// Placeholder data until the real backend exists.
final sampleScheduleEntries = [
  ScheduleEntry(
    date: DateTime(2026, 12, 12),
    time: '08:00 AM',
    sessionType: 'Wedding',
    client: 'Dayang',
    photographer: 'Miri',
    status: ScheduleStatus.confirmed,
    bookingRef: 'BBS-261220-011',
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 12),
    time: '11:00 AM',
    sessionType: 'Wedding',
    client: 'Fong',
    photographer: 'Miri',
    status: ScheduleStatus.pendingVerification,
    bookingRef: 'BBS-261212-014',
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 13),
    sessionType: 'Graduation',
    client: 'Ros',
    photographer: 'Miri',
    status: ScheduleStatus.rejected,
    bookingRef: 'BBS-261213-013',
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 13),
    sessionType: 'Wedding',
    client: 'Umang',
    photographer: 'Miri',
    status: ScheduleStatus.unpaid,
    bookingRef: 'BBS-261219-012',
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 14),
    time: '10:00 AM',
    sessionType: 'Maternity',
    client: 'Siti',
    photographer: 'Miri',
    status: ScheduleStatus.unpaid,
    bookingRef: 'BBS-261214-015',
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 19),
    time: '09:00 AM',
    sessionType: 'Wedding',
    client: 'Umang',
    photographer: 'Miri',
    status: ScheduleStatus.unpaid,
    bookingRef: 'BBS-261219-012',
  ),
  ScheduleEntry(
    date: DateTime(2026, 12, 20),
    time: '11:00 AM',
    sessionType: 'Wedding',
    client: 'Dayang',
    photographer: 'Miri',
    status: ScheduleStatus.confirmed,
    bookingRef: 'BBS-261220-011',
  ),
];

final sampleBlockedDays = {DateTime(2026, 12, 25), DateTime(2026, 12, 26)};

const _red = Color(0xFFC0392B);
const _months = [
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
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

bool _sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a, b);

String _shortMonth(int m) => _months[m - 1].substring(0, 3);

String _dayLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_shortMonth(d.month)}';

enum _ScheduleView { month, week, day }

class AdminScheduleScreen extends StatefulWidget {
  AdminScheduleScreen({
    super.key,
    List<ScheduleEntry>? entries,
    Set<DateTime>? blockedDays,
    DateTime? initialDate,
    this.store,
    this.repository,
    this.onEntrySelected,
  }) : _customEntries = entries,
       _useRepositoryAvailability =
           repository != null ||
           (blockedDays == null &&
               (store == null || identical(store, bookingStore)) &&
               entries == null),
       _repository = repository ?? studioRepository,
       entries = entries ?? sampleScheduleEntries,
       blockedDays = blockedDays ?? sampleBlockedDays,
       initialDate = initialDate ?? DateTime.now();

  final List<ScheduleEntry>? _customEntries;
  final bool _useRepositoryAvailability;
  final StudioRepository _repository;
  final List<ScheduleEntry> entries;
  final Set<DateTime> blockedDays;
  final DateTime initialDate;
  final BookingStore? store;
  final StudioRepository? repository;
  final ValueChanged<ScheduleEntry>? onEntrySelected;

  @override
  State<AdminScheduleScreen> createState() => _AdminScheduleScreenState();
}

class _AdminScheduleScreenState extends State<AdminScheduleScreen> {
  _ScheduleView _view = _ScheduleView.month;
  late DateTime _selected = DateUtils.dateOnly(widget.initialDate);
  late DateTime _month = DateTime(_selected.year, _selected.month);

  BookingStore get _store =>
      widget.store ?? widget.repository?.bookings ?? bookingStore;

  List<ScheduleEntry> get _resolvedEntries {
    final resolved = <ScheduleEntry>[];
    final coveredRefs = <String>{};
    for (final entry in widget.entries) {
      final booking = _store.findForSchedule(
        bookingRef: entry.bookingRef,
        client: entry.client,
        sessionType: entry.sessionType,
      );
      if (booking != null) {
        coveredRefs.add(booking.ref);
        resolved.add(
          entry.copyWith(
            status: _scheduleStatusFromPayment(booking.current.status),
          ),
        );
      } else {
        resolved.add(entry);
      }
    }
    if (widget._customEntries == null) {
      for (final booking in _store.bookings) {
        if (coveredRefs.contains(booking.ref)) continue;
        final parsed = booking.sessionDate;
        if (parsed == null) continue;
        resolved.add(
          ScheduleEntry(
            date: parsed,
            sessionType: booking.packageName,
            client: booking.customerName,
            photographer: 'Miri',
            status: _scheduleStatusFromPayment(booking.current.status),
            bookingRef: booking.ref,
          ),
        );
      }
    }
    return resolved;
  }

  List<ScheduleEntry> _entriesFor(DateTime d) =>
      _resolvedEntries.where((e) => _sameDay(e.date, d)).toList();

  bool _releasesSlot(ScheduleEntry entry) {
    if (entry.status == ScheduleStatus.cancelled) return true;
    final ref = entry.bookingRef;
    if (ref == null) return false;
    return _store.byRef(ref)?.releasesSlot == true;
  }

  List<ScheduleEntry> _activeEntriesFor(DateTime d) =>
      _entriesFor(d).where((e) => !_releasesSlot(e)).toList();

  bool _isManuallyBlocked(DateTime d) {
    final day = DateUtils.dateOnly(d);
    return widget._useRepositoryAvailability
        ? widget._repository.isBlocked(day)
        : widget.blockedDays.any((b) => _sameDay(b, day));
  }

  bool _isClosedWeekday(DateTime d) {
    if (!widget._useRepositoryAvailability) return false;
    final day = DateUtils.dateOnly(d);
    return widget._repository.workingDays[day.weekday - 1].closed;
  }

  bool _isBlocked(DateTime d) => _isManuallyBlocked(d) || _isClosedWeekday(d);

  bool _isFullyBooked(DateTime d) {
    if (!widget._useRepositoryAvailability) return false;
    final day = DateUtils.dateOnly(d);
    return !_isBlocked(day) && !widget._repository.hasOpenSlot(day);
  }

  bool _isUnavailable(DateTime d) => _isBlocked(d) || _isFullyBooked(d);

  void _select(DateTime d) {
    final day = DateUtils.dateOnly(d);
    setState(() {
      _selected = day;
      _month = DateTime(day.year, day.month);
    });
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    setState(() {
      _month = next;
      _selected = DateUtils.dateOnly(next);
    });
  }

  void _shiftDays(int days) => _select(_selected.add(Duration(days: days)));

  Widget _buildDaySection(DateTime date, {bool compact = false}) => _DaySection(
    date: date,
    entries: _entriesFor(date),
    blocked: _isManuallyBlocked(date),
    closedWeekday: _isClosedWeekday(date),
    fullyBooked: _isFullyBooked(date),
    onEntrySelected: widget.onEntrySelected,
    compact: compact,
  );

  @override
  Widget build(BuildContext context) {
    final listenable = widget._useRepositoryAvailability
        ? Listenable.merge([
            _store,
            widget._repository,
            WorkingHoursStore.instance,
          ])
        : _store;

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) => Scaffold(
        backgroundColor: DesignTokens.background,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const ScreenHeader(
                title: 'Schedule',
                fallbackLocation: '/admin/dashboard',
              ),
              const SizedBox(height: 20),
              _ViewSwitcher(
                view: _view,
                onChanged: (v) => setState(() => _view = v),
              ),
              const SizedBox(height: 20),
              switch (_view) {
                _ScheduleView.month => _buildMonth(),
                _ScheduleView.week => _buildWeek(),
                _ScheduleView.day => _buildDay(),
              },
            ],
          ),
        ),
      ),
    );
  }

  // ---- Month ---------------------------------------------------------------

  Widget _buildMonth() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MonthCalendar(
          month: _month,
          selected: _selected,
          activeEntriesFor: _activeEntriesFor,
          isUnavailable: _isUnavailable,
          onSelect: _select,
          onPrev: () => _shiftMonth(-1),
          onNext: () => _shiftMonth(1),
        ),
        const SizedBox(height: 24),
        _buildDaySection(_selected),
      ],
    );
  }

  // ---- Week ----------------------------------------------------------------

  Widget _buildWeek() {
    final monday = DateTime(
      _selected.year,
      _selected.month,
      _selected.day - (_selected.weekday - 1),
    );
    final sunday = monday.add(const Duration(days: 6));
    final title = monday.month == sunday.month
        ? '${monday.day} – ${sunday.day} ${_shortMonth(sunday.month)} ${sunday.year}'
        : '${monday.day} ${_shortMonth(monday.month)} – '
              '${sunday.day} ${_shortMonth(sunday.month)} ${sunday.year}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RangeHeader(
          title: title,
          onPrev: () => _shiftDays(-7),
          onNext: () => _shiftDays(7),
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < 7; i++) ...[
          _buildDaySection(monday.add(Duration(days: i)), compact: true),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  // ---- Day -----------------------------------------------------------------

  Widget _buildDay() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RangeHeader(
          title: '${_dayLabel(_selected)} ${_selected.year}',
          onPrev: () => _shiftDays(-1),
          onNext: () => _shiftDays(1),
        ),
        const SizedBox(height: 16),
        _buildDaySection(_selected),
      ],
    );
  }
}

class _ViewSwitcher extends StatelessWidget {
  const _ViewSwitcher({required this.view, required this.onChanged});

  final _ScheduleView view;
  final ValueChanged<_ScheduleView> onChanged;

  @override
  Widget build(BuildContext context) {
    const labels = {
      _ScheduleView.month: 'Month',
      _ScheduleView.week: 'Week',
      _ScheduleView.day: 'Day',
    };
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFF48453F),
        borderRadius: BorderRadius.circular(40),
      ),
      child: Row(
        children: [
          for (final entry in labels.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: view == entry.key,
                child: GestureDetector(
                  onTap: () => onChanged(entry.key),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: view == entry.key
                          ? DesignTokens.studioYellow
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(32),
                    ),
                    child: Text(
                      entry.value,
                      style: TextStyle(
                        color: view == entry.key
                            ? DesignTokens.cardText
                            : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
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

class _RangeHeader extends StatelessWidget {
  const _RangeHeader({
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

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.month,
    required this.selected,
    required this.activeEntriesFor,
    required this.isUnavailable,
    required this.onSelect,
    required this.onPrev,
    required this.onNext,
  });

  final DateTime month;
  final DateTime selected;
  final List<ScheduleEntry> Function(DateTime) activeEntriesFor;
  final bool Function(DateTime) isUnavailable;
  final ValueChanged<DateTime> onSelect;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  Widget _buildCell(DateTime? date, DateTime today) {
    return _DayCell(
      date: date,
      selected: date != null && _sameDay(date, selected),
      today: date != null && _sameDay(date, today),
      unavailable: date != null && isUnavailable(date),
      entries: date == null ? const [] : activeEntriesFor(date),
      onTap: onSelect,
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = DateTime(month.year, month.month, 1).weekday - 1;
    final cells = <DateTime?>[
      for (var i = 0; i < leading; i++) null,
      for (var d = 1; d <= daysInMonth; d++)
        DateTime(month.year, month.month, d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_months[month.month - 1]} ${month.year}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: DesignTokens.cardText,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Previous month',
                onPressed: onPrev,
                constraints: const BoxConstraints(minWidth: 49, minHeight: 49),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                icon: const Icon(
                  Icons.chevron_left,
                  color: DesignTokens.cardText,
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: onNext,
                constraints: const BoxConstraints(minWidth: 49, minHeight: 49),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                icon: const Icon(
                  Icons.chevron_right,
                  color: DesignTokens.cardText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final d in const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'])
                Expanded(
                  child: Center(
                    child: Text(
                      d,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF595959),
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < cells.length ~/ 7; row++)
            Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(child: _buildCell(cells[row * 7 + col], today)),
              ],
            ),
          const SizedBox(height: 12),
          const Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 8,
            children: [
              _LegendDot(
                color: Colors.white,
                borderColor: DesignTokens.studioYellow,
                borderWidth: 2,
                label: 'Today',
              ),
              _LegendDot(color: DesignTokens.studioYellow, label: 'Selected'),
              _LegendDot(color: DesignTokens.confirmedGreen, label: 'Booked'),
              _LegendDot(color: _red, label: 'Action'),
              _LegendDot(color: Color(0xFFE0E0E0), label: 'Closed / Booked'),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.selected,
    required this.today,
    required this.unavailable,
    required this.entries,
    required this.onTap,
  });

  final DateTime? date;
  final bool selected;
  final bool today;
  final bool unavailable;
  final List<ScheduleEntry> entries;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    if (date == null) return const SizedBox(height: 50);

    final hasAction = entries.any((e) => e.needsAction);
    final dotColor = hasAction
        ? _red
        : entries.isNotEmpty
        ? DesignTokens.confirmedGreen
        : null;

    final bg = selected
        ? DesignTokens.studioYellow
        : unavailable
        ? const Color(0xFFE0E0E0)
        : Colors.transparent;
    final fg = unavailable && !selected
        ? const Color(0xFF595959)
        : DesignTokens.cardText;

    return InkWell(
      onTap: () => onTap(date!),
      customBorder: const CircleBorder(),
      child: SizedBox(
        height: 50,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: today && !selected
                    ? Border.all(color: DesignTokens.studioYellow, width: 2)
                    : null,
              ),
              child: Text(
                '${date!.day}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: fg,
                  fontSize: 14,
                  fontWeight: selected || today
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 6,
              child: dotColor == null
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox(width: 6, height: 6),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    this.borderColor,
    this.borderWidth = 1,
  });

  final Color color;
  final String label;
  final Color? borderColor;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: borderColor == null
                ? null
                : Border.all(color: borderColor!, width: borderWidth),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: const Color(0xFF595959), fontSize: 12),
        ),
      ],
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.date,
    required this.entries,
    required this.blocked,
    required this.closedWeekday,
    required this.fullyBooked,
    required this.onEntrySelected,
    this.compact = false,
  });

  final DateTime date;
  final List<ScheduleEntry> entries;
  final bool blocked;
  final bool closedWeekday;
  final bool fullyBooked;
  final ValueChanged<ScheduleEntry>? onEntrySelected;
  final bool compact;

  String get _countLabel {
    final nonCancelled = entries
        .where((e) => e.status != ScheduleStatus.cancelled)
        .toList();
    if (blocked || closedWeekday) {
      final statusLabel = blocked ? 'Blocked' : 'Closed';
      if (nonCancelled.isEmpty) return statusLabel;
      return nonCancelled.length == 1
          ? '$statusLabel · 1 booking'
          : '$statusLabel · ${nonCancelled.length} bookings';
    }
    if (fullyBooked) {
      if (nonCancelled.isEmpty) return 'Fully booked';
      return nonCancelled.length == 1
          ? 'Fully booked · 1 booking'
          : 'Fully booked · ${nonCancelled.length} bookings';
    }
    if (entries.isEmpty) return 'No bookings';
    if (nonCancelled.isEmpty) return '${entries.length} cancelled';
    if (nonCancelled.every((e) => e.needsAction)) {
      return '${nonCancelled.length} action';
    }
    return nonCancelled.length == 1
        ? '1 booking'
        : '${nonCancelled.length} bookings';
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...entries]
      ..sort((a, b) => (a.time ?? '').compareTo(b.time ?? ''));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                _dayLabel(date),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 20 : 24,
                ),
              ),
            ),
            Text(_countLabel, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
        if (blocked || closedWeekday) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF333333),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              children: [
                const Icon(Icons.block, color: Colors.white70, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    blocked
                        ? 'Studio block — personal / day off'
                        : 'Studio closed — regular day off',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (sorted.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              children: [
                for (var i = 0; i < sorted.length; i++) ...[
                  _EntryTile(
                    entry: sorted[i],
                    onTap: onEntrySelected == null
                        ? null
                        : () => onEntrySelected!(sorted[i]),
                  ),
                  if (i < sorted.length - 1)
                    const Divider(height: 1, color: Color(0xFFE0E0E0)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, this.onTap});

  final ScheduleEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.sessionType,
          style: const TextStyle(
            color: DesignTokens.cardText,
            fontWeight: FontWeight.w600,
            fontSize: 20,
          ),
        ),
        Text(
          '${entry.client} · ${entry.photographer}',
          style: const TextStyle(color: Color(0xFF858585), fontSize: 16),
        ),
      ],
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 420 || entry.time == null) {
              return Row(
                children: [
                  if (entry.time != null)
                    SizedBox(
                      width: 106,
                      child: Text(
                        entry.time!,
                        style: const TextStyle(
                          color: Color(0xFF858585),
                          fontSize: 16,
                        ),
                      ),
                    ),
                  Expanded(child: details),
                  const SizedBox(width: 8),
                  _StatusPill(status: entry.status),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      entry.time!,
                      style: const TextStyle(
                        color: Color(0xFF858585),
                        fontSize: 14,
                      ),
                    ),
                    _StatusPill(status: entry.status),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final ScheduleStatus status;

  @override
  Widget build(BuildContext context) {
    late final String label;
    late final Color bg;
    late final Color fg;
    switch (status) {
      case ScheduleStatus.confirmed:
        label = 'Confirmed';
        bg = DesignTokens.confirmedGreen;
        fg = Colors.white;
      case ScheduleStatus.unpaid:
        label = 'Unpaid';
        bg = _red;
        fg = Colors.white;
      case ScheduleStatus.pendingVerification:
        label = 'Pending verification';
        bg = DesignTokens.studioYellow;
        fg = DesignTokens.cardText;
      case ScheduleStatus.rejected:
        label = 'Rejected';
        bg = _red;
        fg = Colors.white;
      case ScheduleStatus.cancelled:
        label = 'Cancelled';
        bg = const Color(0xFF757575);
        fg = Colors.white;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 14),
      ),
    );
  }
}
