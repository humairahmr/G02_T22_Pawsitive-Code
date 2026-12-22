import 'package:flutter/material.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/state/studio_repository.dart';
import '../../theme/design_tokens.dart';
import '../admin/admin_working_hours_screen.dart';
import '../admin/models/admin_booking.dart';
import '../admin/models/payment_review.dart';
import 'customer_widgets.dart';
import 'models/my_booking.dart';

class CustomerCalendar extends StatefulWidget {
  const CustomerCalendar({
    super.key,
    this.initialDate,
    this.compact = false,
    this.showAvailabilityLegend = false,
    this.disablePastDates = false,
    this.onDateSelected,
  });

  final DateTime? initialDate;
  final bool compact;
  final bool showAvailabilityLegend;
  final bool disablePastDates;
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
    final initialDate = widget.initialDate ?? DateTime.now();
    _visibleMonth = DateTime(initialDate.year, initialDate.month);
    _selectedDate = widget.initialDate;
  }

  @override
  void didUpdateWidget(covariant CustomerCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != oldWidget.initialDate) {
      _selectedDate = widget.initialDate;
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
    final padding = widget.compact ? 14.0 : 20.0;
    final paymentDueByDay = _paymentDueDates();

    return Card(
      color: Colors.white,
      child: Padding(
        padding: EdgeInsets.all(padding),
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
                      fontSize: widget.compact ? 20 : 24,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _changeMonth(-1),
                  tooltip: 'Previous month',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left),
                  color: DesignTokens.cardText,
                ),
                IconButton(
                  onPressed: () => _changeMonth(1),
                  tooltip: 'Next month',
                  visualDensity: VisualDensity.compact,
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
                  _LegendItem(color: customerRed, label: 'Payment due'),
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
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: DesignTokens.cardText,
                          fontWeight: FontWeight.w600,
                          fontSize: widget.compact ? 12 : 14,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: widget.compact ? 36 : 46,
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
                return _buildDay(
                  context,
                  date,
                  dueBookings:
                      paymentDueByDay[DateUtils.dateOnly(date)] ?? const [],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Map<DateTime, List<AdminBooking>> _paymentDueDates() {
    final map = <DateTime, List<AdminBooking>>{};
    for (final myBooking in studioRepository.customerBookings.bookings) {
      final admin = studioRepository.customerBookings.paymentsOf(myBooking.ref);
      if (admin == null) continue;
      final status = customerStatus(admin);
      if (status == CustomerStatus.cancelled ||
          admin.requiresFullPayment ||
          admin.deposit.status != PaymentStatus.paid ||
          admin.balance.status != PaymentStatus.unpaid ||
          admin.balance.amount <= 0) {
        continue;
      }
      final dueDay = DateUtils.dateOnly(
        admin.balanceDueAt ?? StudioRules.balanceDueDate(myBooking.when),
      );
      map.putIfAbsent(dueDay, () => []).add(admin);
    }
    return map;
  }

  Widget _buildDay(
    BuildContext context,
    DateTime date, {
    required List<AdminBooking> dueBookings,
  }) {
    final today = DateUtils.dateOnly(DateTime.now());
    final dayOnly = DateUtils.dateOnly(date);
    final isPast = widget.disablePastDates && dayOnly.isBefore(today);
    final isSelected = _isSameDay(date, _selectedDate);
    final isToday = _isSameDay(date, today);
    final isPaymentDue = dueBookings.isNotEmpty;
    final isClosedWeekday =
        WorkingHoursStore.instance.days[date.weekday - 1].closed;
    final isBlocked = studioRepository.isBlocked(date) || isClosedWeekday;
    // Only "Fully booked" when no time is left, not when one session is
    // already booked that day.
    final isBusy = !isPast && !isBlocked && !studioRepository.hasOpenSlot(date);
    final isUnavailable = isPast || isBlocked || isBusy;
    final reason = isPast
        ? 'Past date'
        : isBlocked
        ? 'Studio closed'
        : 'Fully booked';
    final dueSummary = dueBookings
        .map((b) => '${b.ref} (${formatRm(b.balance.amount)})')
        .join(', ');

    final backgroundColor = isUnavailable
        ? const Color(0xFFE0E0E0)
        : isSelected
        ? DesignTokens.studioYellow
        : Colors.transparent;
    final foregroundColor = isUnavailable
        ? const Color(0xFF9E9E9E)
        : DesignTokens.cardText;
    final border = isSelected
        ? null
        : isPaymentDue
        ? Border.all(color: customerRed, width: 2)
        : isToday
        ? Border.all(color: DesignTokens.studioYellow, width: 2)
        : null;

    return Center(
      child: Semantics(
        button: true,
        selected: isSelected,
        label:
            '${_months[date.month - 1]} ${date.day}, ${date.year}'
            '${isUnavailable ? ', $reason' : ', Available'}'
            '${isPaymentDue ? ', Payment due: $dueSummary' : ''}',
        child: InkWell(
          onTap: isUnavailable
              ? () {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          isPaymentDue
                              ? '$reason · Payment due: $dueSummary'
                              : reason,
                        ),
                      ),
                    );
                }
              : () {
                  _selectDate(date);
                  if (isPaymentDue) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            'Last day for full payment: $dueSummary',
                          ),
                        ),
                      );
                  }
                },
          customBorder: const CircleBorder(),
          child: Container(
            width: widget.compact ? 32 : 40,
            height: widget.compact ? 32 : 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
              border: border,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: foregroundColor,
                    fontSize: widget.compact ? 13 : 15,
                    fontWeight: isSelected || isToday || isPaymentDue
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                if (isPaymentDue)
                  Positioned(
                    bottom: widget.compact ? 3 : 5,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isSelected ? DesignTokens.cardText : customerRed,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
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
    setState(() {
      _selectedDate = date;
    });
    widget.onDateSelected?.call(date);
  }

  bool _isSameDay(DateTime first, DateTime? second) {
    return second != null &&
        first.year == second.year &&
        first.month == second.month &&
        first.day == second.day;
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
              ?.copyWith(color: DesignTokens.cardText, fontSize: 12),
        ),
      ],
    );
  }
}
