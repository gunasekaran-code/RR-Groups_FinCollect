import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';
import 'app_dropdown.dart';

/// What an [AppDateTimePicker] asks for.
enum AppDateTimeMode { date, time, dateTime }

/// The app's date / time picker: one dialog with a month calendar and, when
/// a time is wanted, hour / minute / AM-PM pickers under it. Centred on
/// tablet and web, sliding up from the bottom on phones, like
/// `AppConfirmDialog`. Colours follow the app theme in light and dark mode.
///
/// ```dart
/// final picked = await AppDateTimePicker.show(
///   context: context,
///   initial: _start,
///   firstDate: DateTime.now(),
///   lastDate: DateTime.now().add(const Duration(days: 365)),
/// );
/// if (picked != null) setState(() => _start = picked);
/// ```
class AppDateTimePicker {
  AppDateTimePicker._();

  /// The picked date and time, or null when dismissed. In [AppDateTimeMode.date]
  /// the time is midnight; in [AppDateTimeMode.time] the date is [initial]'s.
  static Future<DateTime?> show({
    required BuildContext context,
    DateTime? initial,
    DateTime? firstDate,
    DateTime? lastDate,
    AppDateTimeMode mode = AppDateTimeMode.dateTime,
    int minuteStep = 5,
    String? title,
  }) {
    final now = DateTime.now();
    final first = DateUtils.dateOnly(firstDate ?? DateTime(now.year - 100));
    final last = DateUtils.dateOnly(lastDate ?? DateTime(now.year + 100));
    var start = initial ?? now;
    // Keep the starting day inside the allowed range.
    if (DateUtils.dateOnly(start).isBefore(first)) {
      start = DateTime(first.year, first.month, first.day, start.hour, start.minute);
    } else if (DateUtils.dateOnly(start).isAfter(last)) {
      start = DateTime(last.year, last.month, last.day, start.hour, start.minute);
    }

    return showGeneralDialog<DateTime>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => const SizedBox.shrink(),
      transitionBuilder: (context, animation, _, __) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        final large = MediaQuery.sizeOf(context).width > 600;
        return SlideTransition(
          position: Tween<Offset>(
            begin: large ? const Offset(0, 0.06) : const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: FadeTransition(
            opacity: large ? curved : const AlwaysStoppedAnimation(1),
            child: Align(
              alignment: large ? Alignment.center : Alignment.bottomCenter,
              child: _PickerSheet(
                initial: start,
                firstDate: first,
                lastDate: last,
                mode: mode,
                minuteStep: minuteStep,
                title: title,
                large: large,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PickerSheet extends StatefulWidget {
  final DateTime initial;
  final DateTime firstDate;
  final DateTime lastDate;
  final AppDateTimeMode mode;
  final int minuteStep;
  final String? title;
  final bool large;

  const _PickerSheet({
    required this.initial,
    required this.firstDate,
    required this.lastDate,
    required this.mode,
    required this.minuteStep,
    required this.title,
    required this.large,
  });

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  late DateTime _day = DateUtils.dateOnly(widget.initial);
  late DateTime _month = DateTime(widget.initial.year, widget.initial.month);
  late int _hour12 = _to12(widget.initial.hour);
  late int _minute = _roundMinute(widget.initial.minute);
  late bool _pm = widget.initial.hour >= 12;

  bool get _wantsDate => widget.mode != AppDateTimeMode.time;
  bool get _wantsTime => widget.mode != AppDateTimeMode.date;

  static int _to12(int h) => h % 12 == 0 ? 12 : h % 12;

  /// The nearest step at or below [m], so a 10:07 start shows 10:05.
  int _roundMinute(int m) => (m ~/ widget.minuteStep) * widget.minuteStep;

  DateTime get _result {
    final hour = (_hour12 % 12) + (_pm ? 12 : 0);
    return switch (widget.mode) {
      AppDateTimeMode.date => _day,
      AppDateTimeMode.time => DateTime(widget.initial.year, widget.initial.month,
          widget.initial.day, hour, _minute),
      AppDateTimeMode.dateTime =>
        DateTime(_day.year, _day.month, _day.day, hour, _minute),
    };
  }

  String get _summary => switch (widget.mode) {
        AppDateTimeMode.date => DateFormat('EEE, d MMM yyyy').format(_result),
        AppDateTimeMode.time => DateFormat('hh:mm a').format(_result),
        AppDateTimeMode.dateTime =>
          DateFormat("EEE, d MMM yyyy '·' hh:mm a").format(_result),
      };

  String get _title =>
      widget.title ??
      switch (widget.mode) {
        AppDateTimeMode.date => 'Select date',
        AppDateTimeMode.time => 'Select time',
        AppDateTimeMode.dateTime => 'Select date & time',
      };

  bool get _canGoBack =>
      _month.isAfter(DateTime(widget.firstDate.year, widget.firstDate.month));
  bool get _canGoForward =>
      _month.isBefore(DateTime(widget.lastDate.year, widget.lastDate.month));

  /// [m] moved inside the allowed range of months.
  DateTime _clampMonth(DateTime m) {
    final first = DateTime(widget.firstDate.year, widget.firstDate.month);
    final last = DateTime(widget.lastDate.year, widget.lastDate.month);
    if (m.isBefore(first)) return first;
    if (m.isAfter(last)) return last;
    return m;
  }

  void _shiftMonth(int by) =>
      setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = context.isDarkMode;
    final media = MediaQuery.of(context);
    final surface = theme.colorScheme.surface;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: widget.large ? 400 : double.infinity,
        constraints: BoxConstraints(maxHeight: media.size.height * 0.92),
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, widget.large ? 20 : media.padding.bottom + 16),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: widget.large
              ? BorderRadius.circular(24)
              : const BorderRadius.vertical(top: Radius.circular(24)),
          border: dark ? Border.all(color: context.hairline) : null,
          boxShadow: [
            BoxShadow(
              color: theme.shadowColor.withValues(alpha: 0.14),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              if (_wantsDate) ...[
                const SizedBox(height: 14),
                _monthBar(context),
                const SizedBox(height: 8),
                _CalendarGrid(
                  month: _month,
                  selected: _day,
                  firstDate: widget.firstDate,
                  lastDate: widget.lastDate,
                  onPick: (d) => setState(() => _day = d),
                ),
              ],
              if (_wantsTime) ...[
                const SizedBox(height: 14),
                if (_wantsDate) Divider(height: 1, color: context.hairline),
                const SizedBox(height: 14),
                _timeRow(context),
              ],
              const SizedBox(height: 18),
              _summaryBox(context),
              const SizedBox(height: 16),
              _actions(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: context.accentTint,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            widget.mode == AppDateTimeMode.time
                ? Icons.schedule_rounded
                : Icons.event_rounded,
            size: 20,
            color: context.accent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: context.textStrong,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
          icon: Icon(Icons.close_rounded, color: context.textSubtle),
        ),
      ],
    );
  }

  Widget _monthBar(BuildContext context) {
    Widget arrow(IconData icon, bool enabled, VoidCallback onTap, String tip) =>
        IconButton(
          tooltip: tip,
          onPressed: enabled ? onTap : null,
          style: IconButton.styleFrom(
            backgroundColor: context.subtleFill,
            disabledBackgroundColor: context.subtleFill.withValues(alpha: 0.4),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            minimumSize: const Size(36, 36),
            fixedSize: const Size(36, 36),
            padding: EdgeInsets.zero,
          ),
          icon: Icon(icon, size: 20, color: enabled ? context.textStrong : context.textSubtle),
        );

    final first = widget.firstDate.year;
    final last = widget.lastDate.year;
    // Long ranges (e.g. history back to 2020) get a year picker so nobody
    // has to tap through dozens of months.
    final multiYear = last > first;

    return Row(
      children: [
        Expanded(
          child: Text(
            DateFormat(multiYear ? 'MMMM' : 'MMMM yyyy').format(_month),
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: context.textStrong,
            ),
          ),
        ),
        if (multiYear) ...[
          SizedBox(
            width: 96,
            child: AppDropdown<int>(
              dense: true,
              value: _month.year,
              maxMenuHeight: 220,
              items: [
                for (var y = last; y >= first; y--)
                  DropdownMenuItem(value: y, child: Text('$y')),
              ],
              onChanged: (y) {
                if (y == null) return;
                setState(() => _month = _clampMonth(DateTime(y, _month.month)));
              },
            ),
          ),
          const SizedBox(width: 8),
        ],
        arrow(Icons.chevron_left_rounded, _canGoBack, () => _shiftMonth(-1),
            'Previous month'),
        const SizedBox(width: 8),
        arrow(Icons.chevron_right_rounded, _canGoForward, () => _shiftMonth(1),
            'Next month'),
      ],
    );
  }

  Widget _timeRow(BuildContext context) {
    final minutes = [for (var m = 0; m < 60; m += widget.minuteStep) m];
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: context.textSubtle,
            ),
          ),
        );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label('Hour'),
              AppDropdown<int>(
                dense: true,
                value: _hour12,
                maxMenuHeight: 220,
                items: [
                  for (var h = 1; h <= 12; h++)
                    DropdownMenuItem(value: h, child: Text(h.toString().padLeft(2, '0'))),
                ],
                onChanged: (v) => setState(() => _hour12 = v ?? _hour12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label('Minute'),
              AppDropdown<int>(
                dense: true,
                value: minutes.contains(_minute) ? _minute : minutes.first,
                maxMenuHeight: 220,
                items: [
                  for (final m in minutes)
                    DropdownMenuItem(value: m, child: Text(m.toString().padLeft(2, '0'))),
                ],
                onChanged: (v) => setState(() => _minute = v ?? _minute),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        _AmPmToggle(pm: _pm, onChanged: (pm) => setState(() => _pm = pm)),
      ],
    );
  }

  Widget _summaryBox(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: context.accentTint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded,
              size: 18, color: context.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _summary,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.textStrong,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => Navigator.pop(context, _result),
            child: const Text('Set', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}

/// Seven columns, Sunday first. Today is outlined, the picked day filled,
/// days outside the allowed range faded and not tappable.
class _CalendarGrid extends StatelessWidget {
  final DateTime month;
  final DateTime selected;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onPick;

  const _CalendarGrid({
    required this.month,
    required this.selected,
    required this.firstDate,
    required this.lastDate,
    required this.onPick,
  });

  static const _weekdays = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final leading = DateTime(month.year, month.month, 1).weekday % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final cells = <DateTime?>[
      for (var i = 0; i < leading; i++) null,
      for (var d = 1; d <= days; d++) DateTime(month.year, month.month, d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    // Today is ringed and the picked day filled in the theme's accent.
    final accent = Theme.of(context).colorScheme.primary;

    return Column(
      children: [
        Row(
          children: [
            for (final w in _weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    w,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.textSubtle,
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
              for (final day in cells.sublist(row * 7, row * 7 + 7))
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: day == null
                        ? const SizedBox.shrink()
                        : _DayCell(
                            day: day,
                            selected: DateUtils.isSameDay(day, selected),
                            today: DateUtils.isSameDay(day, today),
                            enabled: !day.isBefore(firstDate) && !day.isAfter(lastDate),
                            accent: accent,
                            onTap: () => onPick(day),
                          ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  final DateTime day;
  final bool selected;
  final bool today;
  final bool enabled;
  final Color accent;
  final VoidCallback onTap;

  const _DayCell({
    required this.day,
    required this.selected,
    required this.today,
    required this.enabled,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color textColor;
    if (selected) {
      textColor = context.onAccent;
    } else if (!enabled) {
      textColor = context.textSubtle.withValues(alpha: 0.45);
    } else {
      textColor = context.textStrong;
    }

    return Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: selected ? accent : Colors.transparent,
        shape: CircleBorder(
          side: today && !selected
              ? BorderSide(color: accent, width: 1.4)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          hoverColor: context.accentTint,
          child: Center(
            child: Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected || today ? FontWeight.w700 : FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AmPmToggle extends StatelessWidget {
  final bool pm;
  final ValueChanged<bool> onChanged;

  const _AmPmToggle({required this.pm, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget option(String label, bool isPm) {
      final on = pm == isPm;
      return GestureDetector(
        onTap: () => onChanged(isPm),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 46,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? context.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: on ? context.onAccent : context.textSubtle,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.subtleFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [option('AM', false), option('PM', true)],
      ),
    );
  }
}

/// A form field that shows a date / time and opens [AppDateTimePicker] when
/// tapped. Styled by the app theme like the text fields beside it.
class AppDateTimeField extends StatelessWidget {
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final AppDateTimeMode mode;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final String? hintText;
  final int minuteStep;

  /// Overrides the shown text's format, e.g. `DateFormat('dd MMM')`.
  final DateFormat? format;

  const AppDateTimeField({
    super.key,
    required this.value,
    required this.onChanged,
    this.mode = AppDateTimeMode.dateTime,
    this.firstDate,
    this.lastDate,
    this.hintText,
    this.minuteStep = 5,
    this.format,
  });

  DateFormat get _format =>
      format ??
      switch (mode) {
        AppDateTimeMode.date => DateFormat('dd/MM/yyyy'),
        AppDateTimeMode.time => DateFormat('hh:mm a'),
        AppDateTimeMode.dateTime => DateFormat('dd/MM/yyyy, hh:mm a'),
      };

  Future<void> _open(BuildContext context) async {
    final picked = await AppDateTimePicker.show(
      context: context,
      initial: value,
      firstDate: firstDate,
      lastDate: lastDate,
      mode: mode,
      minuteStep: minuteStep,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final v = value;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _open(context),
      child: InputDecorator(
        isEmpty: v == null,
        decoration: InputDecoration(
          hintText: hintText ??
              switch (mode) {
                AppDateTimeMode.date => 'dd/mm/yyyy',
                AppDateTimeMode.time => 'hh:mm',
                AppDateTimeMode.dateTime => 'dd/mm/yyyy, hh:mm',
              },
          hintStyle: TextStyle(color: context.textSubtle),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          suffixIcon: Icon(
            mode == AppDateTimeMode.time
                ? Icons.schedule_rounded
                : Icons.calendar_today_outlined,
            size: 18,
            color: context.textSubtle,
          ),
        ),
        child: v == null
            ? null
            : Text(
                _format.format(v),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.textStrong, fontSize: 14),
              ),
      ),
    );
  }
}
