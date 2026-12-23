import 'package:flutter/material.dart';

import '../../core/domain/validators.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/admin_working_hours_screen.dart';

class CustomerCalendar extends StatefulWidget {
  const CustomerCalendar({
    super.key,
    this.initialDate,
    this.compact = false,
    this.showAvailabilityLegend = false,
    this.disablePastDates = false,
    this.enforceLeadTime = false,
    this.onDateSelected,
  });

  final DateTime? initialDate;
  final bool compact;
  final bool showAvailabilityLegend;
  final bool disablePastDates;
  final bool enforceLeadTime;
  final ValueChanged<DateTime>? onDateSelected;

  @override
  State<CustomerCalendar> createState() => _CustomerCalendarState();
}

class _CustomerCalendarState extends State<CustomerCalendar> {
  static const _weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  static const _months = [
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

  late DateTime _visibleMonth;
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    final initialDate = DateUtils.dateOnly(
      widget.initialDate ?? DateTime.now(),
    );
    _visibleMonth = DateTime(initialDate.year, initialDate.month);
    _selectedDate = widget.initialDate == null
        ? null
        : DateUtils.dateOnly(widget.initialDate!);
  }

  @override
  void didUpdateWidget(covariant CustomerCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != oldWidget.initialDate) {
      _selectedDate = widget.initialDate == null
          ? null
          : DateUtils.dateOnly(widget.initialDate!);
      if (widget.initialDate != null) {
        _visibleMonth = DateTime(
          widget.initialDate!.year,
          widget.initialDate!.month,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        studioRepository,
        WorkingHoursStore.instance,
      ]),
      builder: (context, _) => _buildCalendar(context),
    );
  }

  Widget _buildCalendar(BuildContext context) {
    final theme = Theme.of(context);
    final firstWeekday = DateTime(
      _visibleMonth.year,
      _visibleMonth.month,
    ).weekday;
    final daysInMonth = DateUtils.getDaysInMonth(
      _visibleMonth.year,
      _visibleMonth.month,
    );
    final itemCount = ((firstWeekday - 1 + daysInMonth + 6) ~/ 7) * 7;

    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_months[_visibleMonth.month - 1]} ${_visibleMonth.year}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: DesignTokens.cardText,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _changeMonth(-1),
                  tooltip: 'Previous month',
                  constraints: const BoxConstraints(
                    minWidth: 49,
                    minHeight: 49,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: const Icon(Icons.chevron_left),
                  color: DesignTokens.cardText,
                ),
                IconButton(
                  onPressed: () => _changeMonth(1),
                  tooltip: 'Next month',
                  constraints: const BoxConstraints(
                    minWidth: 49,
                    minHeight: 49,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: const Icon(Icons.chevron_right),
                  color: DesignTokens.cardText,
                ),
              ],
            ),
            if (widget.showAvailabilityLegend) ...[
              const SizedBox(height: 8),
              const Wrap(
                alignment: WrapAlignment.center,
                spacing: 14,
                runSpacing: 8,
                children: [
                  _LegendItem(
                    color: Colors.white,
                    borderColor: Color(0xFFCCCCCC),
                    label: 'Available',
                  ),
                  _LegendItem(
                    color: Color(0xFFE0E0E0),
                    label: 'Closed / Booked',
                  ),
                  _LegendItem(
                    color: DesignTokens.studioYellow,
                    label: 'Selected',
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                for (final weekday in _weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekday,
                        style: theme.textTheme.bodySmall?.copyWith(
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
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: 48,
              ),
              itemCount: itemCount,
              itemBuilder: (context, index) {
                final day = index - firstWeekday + 2;
                if (day < 1 || day > daysInMonth) {
                  return const SizedBox.shrink();
                }

                final date = DateTime(
                  _visibleMonth.year,
                  _visibleMonth.month,
                  day,
                );
                return _buildDay(context, date);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDay(BuildContext context, DateTime date) {
    final today = DateUtils.dateOnly(DateTime.now());
    final dayOnly = DateUtils.dateOnly(date);
    final isPast = widget.disablePastDates && dayOnly.isBefore(today);
    final isTooSoon =
        widget.enforceLeadTime &&
        !isPast &&
        StudioValidators.isBookingDateTooSoon(dayOnly, now: today);
    final isDisabled = isPast || isTooSoon;
    final isSelected = DateUtils.isSameDay(dayOnly, _selectedDate);
    final isToday = DateUtils.isSameDay(dayOnly, today);
    final isClosedWeekday =
        WorkingHoursStore.instance.days[dayOnly.weekday - 1].closed;
    final isBlocked = studioRepository.isBlocked(dayOnly) || isClosedWeekday;
    // Only "Fully booked" when no time is left, not when one session is
    // already booked that day.
    final isBusy =
        !isDisabled && !isBlocked && !studioRepository.hasOpenSlot(dayOnly);
    final isClosedOrBooked = !isDisabled && (isBlocked || isBusy);
    final isUnavailable = isDisabled || isClosedOrBooked;
    final reason = isPast
        ? 'Past date'
        : isTooSoon
        ? StudioValidators.bookingLeadTimeMessage
        : isBlocked
        ? 'Studio closed'
        : 'Fully booked';

    final backgroundColor = isClosedOrBooked
        ? const Color(0xFFE0E0E0)
        : isSelected && !isDisabled
        ? DesignTokens.studioYellow
        : Colors.transparent;
    final foregroundColor = isClosedOrBooked
        ? const Color(0xFF595959)
        : isDisabled
        ? const Color(0xFF757575)
        : DesignTokens.cardText;
    final border = isSelected && !isDisabled
        ? null
        : isToday
        ? Border.all(color: DesignTokens.studioYellow, width: 2)
        : null;

    return Center(
      child: Semantics(
        button: true,
        selected: isSelected && !isDisabled,
        label:
            '${_months[dayOnly.month - 1]} ${dayOnly.day}, ${dayOnly.year}'
            '${isUnavailable ? ', $reason' : ', Available'}',
        child: InkWell(
          onTap: isTooSoon
              ? () => _showLeadTimePopup(context)
              : isUnavailable
              ? () {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(content: Text(reason)));
                }
              : () => _selectDate(dayOnly),
          customBorder: const CircleBorder(),
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
              border: border,
            ),
            child: Text(
              '${dayOnly.day}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: foregroundColor,
                fontSize: 14,
                fontWeight: (isSelected && !isDisabled) || isToday
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _changeMonth(int offset) {
    setState(() {
      _visibleMonth = DateTime(
        _visibleMonth.year,
        _visibleMonth.month + offset,
      );
    });
  }

  void _selectDate(DateTime date) {
    final dayOnly = DateUtils.dateOnly(date);
    setState(() {
      _selectedDate = dayOnly;
    });
    widget.onDateSelected?.call(dayOnly);
  }

  void _showLeadTimePopup(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Booking date unavailable'),
        content: const Text(StudioValidators.bookingLeadTimeMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Okay'),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    this.borderColor,
  });

  final Color color;
  final String label;
  final Color? borderColor;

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
                : Border.all(color: borderColor!),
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
