import 'package:flutter/material.dart';

import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';

// ─── Data model ──────────────────────────────────────────────────────────────

class TimeSlot {
  TimeSlot({required this.start, required this.end});
  String start; // e.g. '09:00 AM'
  String end; // e.g. '06:00 PM'

  Map<String, Object?> toJson() => {'start': start, 'end': end};

  factory TimeSlot.fromJson(Map<String, Object?> json) => TimeSlot(
    start: json['start'] as String? ?? '09:00 AM',
    end: json['end'] as String? ?? '06:00 PM',
  );
}

class DaySchedule {
  DaySchedule({required this.slots, this.closed = false});
  List<TimeSlot> slots;
  bool closed;

  Map<String, Object?> toJson() => {
    'closed': closed,
    'slots': slots.map((s) => s.toJson()).toList(),
  };

  factory DaySchedule.fromJson(Map<String, Object?> json) => DaySchedule(
    closed: json['closed'] as bool? ?? false,
    slots: (json['slots'] as List<Object?>? ?? const [])
        .whereType<Map>()
        .map((m) => TimeSlot.fromJson(m.cast<String, Object?>()))
        .toList(),
  );
}

// ─── Global store (singleton, ChangeNotifier) ─────────────────────────────

class WorkingHoursStore extends ChangeNotifier {
  static final WorkingHoursStore instance = WorkingHoursStore._();
  WorkingHoursStore._();

  /// Index 0 = Mon … 6 = Sun
  final List<DaySchedule> _days = [
    DaySchedule(
      slots: [
        TimeSlot(start: '09:00 AM', end: '02:00 PM'),
        TimeSlot(start: '04:00 PM', end: '06:00 PM'),
      ],
    ),
    DaySchedule(
      slots: [TimeSlot(start: '09:00 AM', end: '06:00 PM')],
    ),
    DaySchedule(
      slots: [TimeSlot(start: '09:00 AM', end: '06:00 PM')],
    ),
    DaySchedule(
      slots: [TimeSlot(start: '09:00 AM', end: '06:00 PM')],
    ),
    DaySchedule(
      slots: [TimeSlot(start: '09:00 AM', end: '06:00 PM')],
    ),
    DaySchedule(
      slots: [TimeSlot(start: '10:00 AM', end: '04:00 PM')],
    ),
    DaySchedule(slots: [], closed: true),
  ];

  Set<DateTime> _blockedDates = {};

  List<DaySchedule> get days => List.unmodifiable(_days);
  Set<DateTime> get blockedDates => Set.unmodifiable(_blockedDates);

  /// Checks that the start and entire duration fit within one working period.
  bool isWithinWorkingHours(
    DateTime dateTime, {
    Duration duration = Duration.zero,
  }) {
    final schedule = _days[dateTime.weekday - 1];
    if (duration.isNegative || schedule.closed || schedule.slots.isEmpty) {
      return false;
    }
    final minutes = dateTime.hour * 60 + dateTime.minute;
    final sessionEnd = dateTime.add(duration);
    for (final slot in schedule.slots) {
      final start = _parseMinutes(slot.start);
      final end = _parseMinutes(slot.end);
      if (start != null && end != null && minutes >= start && minutes < end) {
        final closesAt = dateTime.copyWith(
          hour: end ~/ 60,
          minute: end % 60,
          second: 0,
          millisecond: 0,
          microsecond: 0,
        );
        if (!sessionEnd.isAfter(closesAt)) return true;
      }
    }
    return false;
  }

  static int? _parseMinutes(String raw) {
    final m = RegExp(
      r'^(\d{1,2}):(\d{2})\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(raw.trim());
    if (m == null) return null;
    final h12 = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h12 < 1 || h12 > 12 || min > 59) return null;
    final isPm = m.group(3)!.toUpperCase() == 'PM';
    final h24 = (h12 % 12) + (isPm ? 12 : 0);
    return h24 * 60 + min;
  }

  static String? validationError(List<DaySchedule> days) {
    if (days.length != 7) return 'Provide hours for all seven days.';
    for (var i = 0; i < days.length; i++) {
      final day = days[i];
      if (day.closed) continue;
      final name = _dayNames[i];
      if (day.slots.isEmpty) {
        return '$name needs a time slot or must be closed.';
      }
      final intervals = <(int, int)>[];
      for (final slot in day.slots) {
        final start = _parseMinutes(slot.start);
        final end = _parseMinutes(slot.end);
        if (start == null || end == null || start >= end) {
          return '$name must have a valid start time before the end time.';
        }
        if (intervals.any((other) => start < other.$2 && end > other.$1)) {
          return '$name has overlapping time slots. Adjust the hours before saving.';
        }
        intervals.add((start, end));
      }
    }
    return null;
  }

  /// Start times (minutes since midnight) that fit [durationMinutes] inside
  /// configured working hours on [date]'s weekday.
  List<int> openSlotMinutes(
    DateTime date, {
    int stepMinutes = 60,
    int durationMinutes = 60,
  }) {
    final schedule = _days[date.weekday - 1];
    if (schedule.closed || schedule.slots.isEmpty) return const [];
    final results = <int>[];
    for (final slot in schedule.slots) {
      final start = _parseMinutes(slot.start);
      final end = _parseMinutes(slot.end);
      if (start == null || end == null || start >= end) continue;
      for (var m = start; m + durationMinutes <= end; m += stepMinutes) {
        results.add(m);
      }
    }
    results.sort();
    return results;
  }

  void replaceAll(List<DaySchedule> updated, Set<DateTime> blocked) {
    for (var i = 0; i < 7 && i < updated.length; i++) {
      _days[i] = updated[i];
    }
    _blockedDates = blocked.map(DateUtils.dateOnly).toSet();
    notifyListeners();
  }

  void update(List<DaySchedule> updated, Set<DateTime> blocked) {
    final error = validationError(updated);
    if (error != null) throw ArgumentError(error);
    replaceAll(updated, blocked);
  }
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

List<String> _buildTimeOptions() {
  final list = <String>[];
  for (var h = 0; h < 24; h++) {
    for (var m = 0; m < 60; m += 30) {
      final hour12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
      final ampm = h < 12 ? 'AM' : 'PM';
      final hh = hour12.toString().padLeft(2, '0');
      final mm = m.toString().padLeft(2, '0');
      list.add('$hh:$mm $ampm');
    }
  }
  return list;
}

final _timeOptions = _buildTimeOptions();

String _formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

// ─── Screen ───────────────────────────────────────────────────────────────────

class AdminWorkingHoursScreen extends StatelessWidget {
  const AdminWorkingHoursScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WorkingHoursStore.instance,
      builder: (context, _) {
        final store = WorkingHoursStore.instance;
        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const ScreenHeader(
                  title: 'Working hours',
                  fallbackLocation: '/admin/settings',
                ),
                const SizedBox(height: 20),
                // ── summary card ──────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < 7; i++) ...[
                        _DaySummaryRow(
                          dayName: _dayNames[i],
                          schedule: store.days[i],
                        ),
                        if (i < 6)
                          const Divider(height: 1, color: Color(0xFFF0F0F0)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                // ── blocked dates ─────────────────────────────────────────
                if (store.blockedDates.isNotEmpty) ...[
                  Text(
                    'Blocked dates',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: store.blockedDates.map((d) {
                      return Chip(
                        label: Text(_formatDate(d)),
                        backgroundColor: Colors.white,
                        labelStyle: const TextStyle(
                          color: DesignTokens.cardText,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                ],
                // ── edit button ───────────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => _openEditor(context),
                    child: const Text(
                      'Edit working hours',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openEditor(BuildContext context) async {
    final store = WorkingHoursStore.instance;
    // Deep-copy current state for editing
    final editDays = store.days
        .map(
          (d) => DaySchedule(
            slots: d.slots
                .map((s) => TimeSlot(start: s.start, end: s.end))
                .toList(),
            closed: d.closed,
          ),
        )
        .toList();
    final editBlocked = Set<DateTime>.from(store.blockedDates);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _WorkingHoursEditor(
        days: editDays,
        blockedDates: editBlocked,
        onSave: (days, blocked) {
          store.update(days, blocked);
        },
      ),
    );
  }
}

// ─── Summary row ─────────────────────────────────────────────────────────────

class _DaySummaryRow extends StatelessWidget {
  const _DaySummaryRow({required this.dayName, required this.schedule});

  final String dayName;
  final DaySchedule schedule;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 42),
            child: Text(
              dayName,
              style: const TextStyle(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (schedule.closed)
            const Expanded(
              child: Text(
                'Closed',
                style: TextStyle(color: Color(0xFF858585), fontSize: 14),
              ),
            )
          else
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: schedule.slots.map((s) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _TimeChip(label: s.start),
                        const Text(
                          '–',
                          style: TextStyle(color: DesignTokens.cardText),
                        ),
                        _TimeChip(label: s.end),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: DesignTokens.cardText,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

// ─── Editor bottom sheet ──────────────────────────────────────────────────────

class _WorkingHoursEditor extends StatefulWidget {
  const _WorkingHoursEditor({
    required this.days,
    required this.blockedDates,
    required this.onSave,
  });

  final List<DaySchedule> days;
  final Set<DateTime> blockedDates;
  final void Function(List<DaySchedule>, Set<DateTime>) onSave;

  @override
  State<_WorkingHoursEditor> createState() => _WorkingHoursEditorState();
}

class _WorkingHoursEditorState extends State<_WorkingHoursEditor> {
  late final List<DaySchedule> _days;
  late final Set<DateTime> _blocked;
  final Set<int> _selectedDays = {0}; // 0=Mon default

  @override
  void initState() {
    super.initState();
    _days = widget.days;
    _blocked = widget.blockedDates;
  }

  void _toggleDay(int idx) {
    setState(() {
      if (_selectedDays.contains(idx)) {
        if (_selectedDays.length > 1) _selectedDays.remove(idx);
      } else {
        _selectedDays.add(idx);
      }
    });
  }

  /// Add a slot – copies to all selected days
  void _addSlot() {
    setState(() {
      final newSlot = TimeSlot(start: '09:00 AM', end: '06:00 PM');
      for (final idx in _selectedDays) {
        _days[idx].slots.add(TimeSlot(start: newSlot.start, end: newSlot.end));
        _days[idx].closed = false;
      }
    });
  }

  void _removeSlot(int dayIdx, int slotIdx) {
    setState(() {
      for (final idx in _selectedDays) {
        if (slotIdx < _days[idx].slots.length) {
          _days[idx].slots.removeAt(slotIdx);
          if (_days[idx].slots.isEmpty) _days[idx].closed = true;
        }
      }
    });
  }

  void _updateSlotTime(int dayIdx, int slotIdx, bool isStart, String time) {
    setState(() {
      if (isStart) {
        _days[dayIdx].slots[slotIdx].start = time;
      } else {
        _days[dayIdx].slots[slotIdx].end = time;
      }
      // Mirror change to all other selected days
      for (final idx in _selectedDays) {
        if (idx == dayIdx) continue;
        if (slotIdx < _days[idx].slots.length) {
          if (isStart) {
            _days[idx].slots[slotIdx].start = time;
          } else {
            _days[idx].slots[slotIdx].end = time;
          }
        }
      }
    });
  }

  Future<void> _pickBlockDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final lastDate = DateUtils.addDaysToDate(today, 365);
    bool isBlocked(DateTime day) => _blocked.any((d) => _sameDay(d, day));

    // showDatePicker requires initialDate to satisfy selectableDayPredicate.
    DateTime? initialDate;
    for (
      var day = today;
      !day.isAfter(lastDate);
      day = DateUtils.addDaysToDate(day, 1)
    ) {
      if (!isBlocked(day)) {
        initialDate = day;
        break;
      }
    }
    if (initialDate == null) return;

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: today,
      lastDate: lastDate,
      selectableDayPredicate: (day) => !isBlocked(day),
      builder: (context, child) => Theme(
        data: ThemeData.light().copyWith(
          colorScheme: const ColorScheme.light(
            primary: DesignTokens.studioYellow,
            onPrimary: DesignTokens.cardText,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;

    final normalized = DateUtils.dateOnly(picked);
    final affected = studioRepository.bookingsOnDate(normalized);
    if (affected.isNotEmpty) {
      final names = affected
          .map((b) => '${b.customerName} (${b.packageName})')
          .join('\n• ');
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          title: Text(
            'Existing bookings on ${_formatDate(normalized)}',
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'Blocking this date affects:\n• $names\n\nBookings will NOT be deleted. You can keep them and contact the clients to reschedule.',
            style: const TextStyle(color: DesignTokens.cardText),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel block'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF9B2C1F),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Block & keep bookings'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }

    setState(() {
      _blocked.add(normalized);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    // Show slots of the first selected day
    final primaryIdx = _selectedDays.first;
    final error = WorkingHoursStore.validationError(_days);
    final primarySchedule = _days[primaryIdx];

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, bottomInset + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // drag handle
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD0D0D0),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // ── day selector ─────────────────────────────────────────────
            Text(
              'Set working hours',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              children: List.generate(7, (i) {
                final selected = _selectedDays.contains(i);
                return GestureDetector(
                  onTap: () => _toggleDay(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? DesignTokens.studioYellow
                          : const Color(0xFFF0F0F0),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _dayNames[i],
                      style: TextStyle(
                        color: selected
                            ? DesignTokens.cardText
                            : const Color(0xFF858585),
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 20),
            // ── time slots ───────────────────────────────────────────────
            if (primarySchedule.closed)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Closed – tap + to add hours',
                  style: TextStyle(color: Color(0xFF858585)),
                ),
              )
            else
              for (var si = 0; si < primarySchedule.slots.length; si++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = MediaQuery.textScalerOf(context)
                          .scale(1);
                      final stackSlots =
                          constraints.maxWidth < 360 || textScale > 1.2;
                      final deleteBtn = IconButton(
                        onPressed: () => _removeSlot(primaryIdx, si),
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Color(0xFFE53935),
                        ),
                        tooltip: 'Delete slot',
                      );
                      final startDropdown = _TimeDropdown(
                        value: primarySchedule.slots[si].start,
                        onChanged: (t) =>
                            _updateSlotTime(primaryIdx, si, true, t),
                      );
                      final endDropdown = _TimeDropdown(
                        value: primarySchedule.slots[si].end,
                        onChanged: (t) =>
                            _updateSlotTime(primaryIdx, si, false, t),
                      );
                      final addBtn = si == primarySchedule.slots.length - 1
                          ? IconButton(
                              onPressed: _addSlot,
                              icon: const Icon(
                                Icons.add_circle_outline,
                                color: DesignTokens.cardText,
                              ),
                              tooltip: 'Add time slot',
                            )
                          : const SizedBox(width: 48);

                      if (stackSlots) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                deleteBtn,
                                const SizedBox(width: 4),
                                Expanded(child: startDropdown),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const SizedBox(
                                  width: 52,
                                  child: Center(
                                    child: Text(
                                      'to',
                                      style: TextStyle(
                                        color: DesignTokens.cardText,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(child: endDropdown),
                                addBtn,
                              ],
                            ),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          deleteBtn,
                          const SizedBox(width: 4),
                          Expanded(child: startDropdown),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '–',
                              style: TextStyle(
                                color: DesignTokens.cardText,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Expanded(child: endDropdown),
                          addBtn,
                        ],
                      );
                    },
                  ),
                ),
            if (primarySchedule.slots.isEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addSlot,
                  icon: const Icon(Icons.add),
                  label: const Text('Add time slot'),
                  style: TextButton.styleFrom(
                    foregroundColor: DesignTokens.cardText,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            // ── block date ───────────────────────────────────────────────
            Text(
              'Block date',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: DesignTokens.cardText,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 10),
            if (_blocked.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _blocked.map((d) {
                  return Chip(
                    label: Text(_formatDate(d)),
                    backgroundColor: const Color(0xFFEEEEEE),
                    deleteIcon: const Icon(Icons.close, size: 16),
                    onDeleted: () => setState(() => _blocked.remove(d)),
                    labelStyle: const TextStyle(color: DesignTokens.cardText),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              onPressed: _pickBlockDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: const Text('Set block date'),
              style: OutlinedButton.styleFrom(
                foregroundColor: DesignTokens.cardText,
                side: const BorderSide(color: Color(0xFFCCCCCC)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 24),
            // ── actions ──────────────────────────────────────────────────
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  error,
                  style: const TextStyle(color: Color(0xFF9B2C1F)),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DesignTokens.cardText,
                      side: const BorderSide(color: Color(0xFFCCCCCC)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: error != null
                        ? null
                        : () {
                            widget.onSave(_days, _blocked);
                            Navigator.of(context).pop();
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: DesignTokens.studioYellow,
                      foregroundColor: DesignTokens.cardText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text(
                      'Save',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Time dropdown ────────────────────────────────────────────────────────────

class _TimeDropdown extends StatelessWidget {
  const _TimeDropdown({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFDDDDDD)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _timeOptions.contains(value) ? value : _timeOptions.first,
          isExpanded: true,
          dropdownColor: Colors.white,
          style: const TextStyle(
            color: DesignTokens.cardText,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          icon: const Icon(
            Icons.keyboard_arrow_down,
            color: DesignTokens.cardText,
            size: 18,
          ),
          items: _timeOptions
              .map((t) => DropdownMenuItem(value: t, child: Text(t)))
              .toList(),
          onChanged: (t) {
            if (t != null) onChanged(t);
          },
        ),
      ),
    );
  }
}
