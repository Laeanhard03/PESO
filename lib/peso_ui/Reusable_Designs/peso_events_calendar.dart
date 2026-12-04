import 'package:flutter/material.dart';

import 'peso_theme.dart';

class PesoEventsCalendar extends StatefulWidget {
  const PesoEventsCalendar({
    super.key,
    required this.events,
    this.loading = false,
    this.error,
    this.onRetry,
    this.primary = const Color(0xFF236349),
    this.textDark = const Color(0xFF17352B),
    this.textLight = const Color(0xFF52675D),
    this.initialDate,
  });

  final List<Map<String, dynamic>> events;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  final Color primary;
  final Color textDark;
  final Color textLight;
  final DateTime? initialDate;

  @override
  State<PesoEventsCalendar> createState() => _PesoEventsCalendarState();
}

class _PesoEventsCalendarState extends State<PesoEventsCalendar> {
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
  static const _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  late DateTime _selectedDate;
  late DateTime _visibleMonth;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(initial.year, initial.month, initial.day);
    _visibleMonth = DateTime(initial.year, initial.month);
  }

  DateTime? _eventDate(Map<String, dynamic> event) {
    final value = event['date']?.toString() ?? '';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null ||
        DateTime(
              parsed.year,
              parsed.month,
              parsed.day,
            ).toIso8601String().substring(0, 10) !=
            value) {
      return null;
    }
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Color _accent(BuildContext context) =>
      context.isPesoDark ? context.pesoAccent : widget.primary;

  Color _primaryText(BuildContext context) =>
      context.isPesoDark ? context.pesoTextPrimary : widget.textDark;

  Color _secondaryText(BuildContext context) =>
      context.isPesoDark ? context.pesoTextSecondary : widget.textLight;

  List<Map<String, dynamic>> _eventsOn(DateTime date) =>
      widget.events.where((event) => _eventDate(event) == date).toList();

  void _changeMonth(int offset) {
    setState(() {
      _visibleMonth = DateTime(
        _visibleMonth.year,
        _visibleMonth.month + offset,
      );
      _selectedDate = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    });
  }

  Widget _dayCell(DateTime date, DateTime today, BuildContext context) {
    final isSelected = date == _selectedDate;
    final isToday = date == today;
    final hasEvent = _eventsOn(date).isNotEmpty;
    final fill = isSelected
        ? _accent(context)
        : hasEvent
        ? context.pesoSoftGreen
        : Colors.transparent;
    final textColor = isSelected ? Colors.white : _primaryText(context);
    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '${_months[date.month - 1]} ${date.day}, ${date.year}'
          '${hasEvent ? ', event scheduled' : ''}',
      child: InkWell(
        key: Key('peso-calendar-day-${_dateKey(date)}'),
        borderRadius: BorderRadius.circular(24),
        onTap: () => setState(() => _selectedDate = date),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 34,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(24),
            border: hasEvent && !isSelected
                ? Border.all(color: _accent(context), width: 1)
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${date.day}',
                style: TextStyle(
                  color: textColor,
                  fontSize: 12,
                  height: 1.05,
                  fontWeight: isSelected || isToday || hasEvent
                      ? FontWeight.w800
                      : FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              if (hasEvent)
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFF7D34D)
                        : _accent(context),
                    shape: BoxShape.circle,
                  ),
                )
              else
                const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _eventDetails(BuildContext context, Map<String, dynamic> event) {
    final time = event['time']?.toString().trim() ?? '';
    final venue = event['venue']?.toString().trim() ?? '';
    final description = event['description']?.toString().trim() ?? '';
    final date = _eventDate(event) ?? _selectedDate;
    return Container(
      key: ValueKey('peso-calendar-event-${event['id'] ?? event['title']}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.pesoSoftGreen,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: _accent(context),
              shape: BoxShape.circle,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _months[date.month - 1].substring(0, 3).toUpperCase(),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 7,
                    height: 1,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  date.day.toString().padLeft(2, '0'),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 7,
                  runSpacing: 3,
                  children: [
                    Text(
                      event['title']?.toString() ?? 'PESO event',
                      style: TextStyle(
                        color: _primaryText(context),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: context.pesoRaisedSurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'PESO Event',
                        style: TextStyle(
                          color: _accent(context),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (time.isNotEmpty || venue.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    [time, venue].where((part) => part.isNotEmpty).join(' · '),
                    style: TextStyle(
                      color: _secondaryText(context),
                      fontSize: 10.5,
                      height: 1.3,
                    ),
                  ),
                ],
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: TextStyle(
                      color: _primaryText(context),
                      fontSize: 10.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyDetails(BuildContext context) {
    final selectedDate =
        '${_months[_selectedDate.month - 1]} ${_selectedDate.day}';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Row(
        children: [
          Icon(
            Icons.event_busy_outlined,
            color: _secondaryText(context),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'No events scheduled for $selectedDate.',
              style: TextStyle(color: _secondaryText(context), fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthButton(
    BuildContext context, {
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) => SizedBox(
    width: 28,
    height: 28,
    child: Material(
      color: context.pesoRaisedSurface,
      shape: const CircleBorder(),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        onPressed: onPressed,
        icon: Icon(icon, size: 17, color: _primaryText(context)),
      ),
    ),
  );

  Widget _titleBlock(BuildContext context) => Row(
    children: [
      Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: context.pesoSoftGreen,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.calendar_month_rounded,
          color: _accent(context),
          size: 15,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PESO Montalban • Upcoming Events',
              style: TextStyle(
                color: _primaryText(context),
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'Tap a highlighted date to view event details',
              style: TextStyle(
                color: _secondaryText(context),
                fontSize: 10,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _monthControls(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _monthButton(
        context,
        key: const Key('peso-calendar-previous-month'),
        tooltip: 'Previous month',
        icon: Icons.chevron_left_rounded,
        onPressed: () => _changeMonth(-1),
      ),
      const SizedBox(width: 8),
      Text(
        '${_months[_visibleMonth.month - 1].substring(0, 3)} ${_visibleMonth.year}',
        key: const Key('peso-calendar-month'),
        style: TextStyle(
          color: _primaryText(context),
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(width: 8),
      _monthButton(
        context,
        key: const Key('peso-calendar-next-month'),
        tooltip: 'Next month',
        icon: Icons.chevron_right_rounded,
        onPressed: () => _changeMonth(1),
      ),
    ],
  );

  Widget _header(BuildContext context, bool compact) => compact
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _titleBlock(context),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: _monthControls(context),
            ),
          ],
        )
      : Row(
          children: [
            Expanded(child: _titleBlock(context)),
            _monthControls(context),
          ],
        );

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final dayCount = DateTime(
      _visibleMonth.year,
      _visibleMonth.month + 1,
      0,
    ).day;
    final leadingDays =
        DateTime(_visibleMonth.year, _visibleMonth.month, 1).weekday % 7;
    final dates = <DateTime?>[
      for (var index = 0; index < leadingDays; index++) null,
      for (var day = 1; day <= dayCount; day++)
        DateTime(_visibleMonth.year, _visibleMonth.month, day),
    ];
    while (dates.length % 7 != 0) {
      dates.add(null);
    }
    final selectedEvents = _eventsOn(_selectedDate);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 520;
        return Container(
          key: const Key('peso-events-calendar-container'),
          width: double.infinity,
          padding: EdgeInsets.all(compact ? 12 : 18),
          decoration: BoxDecoration(
            color: context.pesoSurface,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: context.pesoBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: context.isPesoDark ? 0.12 : 0.06,
                ),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(context, compact),
              SizedBox(height: compact ? 10 : 12),
              Row(
                children: [
                  for (final weekday in _weekdays)
                    Expanded(
                      child: Center(
                        child: Text(
                          weekday,
                          style: TextStyle(
                            color: _secondaryText(context),
                            fontSize: compact ? 9.5 : 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              LayoutBuilder(
                builder: (context, constraints) {
                  final cellWidth = constraints.maxWidth / 7;
                  return GridView.count(
                    crossAxisCount: 7,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: (cellWidth / 36).clamp(1.0, 4.5),
                    children: [
                      for (final date in dates)
                        date == null
                            ? const SizedBox.shrink()
                            : _dayCell(date, today, context),
                    ],
                  );
                },
              ),
              const SizedBox(height: 6),
              if (widget.loading)
                const LinearProgressIndicator(minHeight: 2)
              else if (widget.error != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (widget.onRetry != null)
                      TextButton(
                        onPressed: widget.onRetry,
                        child: const Text('Retry'),
                      ),
                  ],
                ),
              const Divider(height: 20),
              if (selectedEvents.isEmpty)
                _emptyDetails(context)
              else
                for (final event in selectedEvents)
                  _eventDetails(context, event),
            ],
          ),
        );
      },
    );
  }
}
