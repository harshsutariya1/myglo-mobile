import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/widgets/snackbar_utils.dart';
import '../../../../shared/bookings/models/working_hours.dart';
import 'schedule_widgets.dart';

/// Edits a week of hours, a card per day: open or not, up to three time
/// ranges, and copying a day to others. Used for the salon's opening hours
/// and, with [salonHours], for one professional's own hours.
///
/// Starts from [initial]; give it a new key to start again from other hours.
class WeeklyHoursEditor extends StatefulWidget {
  const WeeklyHoursEditor({
    super.key,
    required this.initial,
    required this.onChanged,
    this.enabled = true,
    this.salonHours,
  });

  final WeeklySchedule initial;
  final ValueChanged<WeeklySchedule> onChanged;
  final bool enabled;

  /// When editing a professional: the salon's opening hours. Theirs only
  /// count inside these, so a day that goes outside says so.
  final WeeklySchedule? salonHours;

  @override
  State<WeeklyHoursEditor> createState() => _WeeklyHoursEditorState();
}

class _WeeklyHoursEditorState extends State<WeeklyHoursEditor> {
  static const _defaultOpen = 9 * 60;
  static const _defaultClose = 17 * 60;

  /// The edited week, keyed by ISO weekday.
  late final Map<int, List<WorkingHoursRange>> _draft = {
    for (var day = 1; day <= 7; day++) day: widget.initial.on(day),
  };

  bool get _forProfessional => widget.salonHours != null;

  void _change(VoidCallback edit) {
    setState(edit);
    widget.onChanged(WeeklySchedule([for (final day in _draft.values) ...day]));
  }

  void _setDay(int weekday, List<WorkingHoursRange> ranges) => _change(() => _draft[weekday] = ranges);

  /// A day's usual hours: the salon's for a professional, or 9 to 5.
  List<WorkingHoursRange> _usualHours(int weekday) {
    final salon = widget.salonHours?.on(weekday) ?? const [];
    return salon.isNotEmpty
        ? salon
        : [WorkingHoursRange(weekday: weekday, opensMinutes: _defaultOpen, closesMinutes: _defaultClose)];
  }

  void _toggleDay(int weekday, bool open) {
    HapticFeedback.selectionClick();
    _setDay(weekday, open ? _usualHours(weekday) : const []);
  }

  void _applyPreset(Iterable<int> weekdays) {
    HapticFeedback.selectionClick();
    _change(() {
      for (var day = 1; day <= 7; day++) {
        _draft[day] = weekdays.contains(day)
            ? [WorkingHoursRange(weekday: day, opensMinutes: _defaultOpen, closesMinutes: _defaultClose)]
            : const [];
      }
    });
  }

  void _copySalonHours() {
    HapticFeedback.selectionClick();
    _change(() {
      for (var day = 1; day <= 7; day++) {
        _draft[day] = widget.salonHours!.on(day);
      }
    });
  }

  void _copyDay(int from, Iterable<int> to) {
    HapticFeedback.selectionClick();
    final source = _draft[from] ?? const [];
    _change(() {
      for (final day in to) {
        if (day == from) continue;
        _draft[day] = [
          for (final range in source)
            WorkingHoursRange(weekday: day, opensMinutes: range.opensMinutes, closesMinutes: range.closesMinutes),
        ];
      }
    });
    context.showAppSnackBar('Copied ${_dayName(from)} hours');
  }

  Future<void> _editTime(int weekday, int index, {required bool opening}) async {
    final ranges = [...?_draft[weekday]];
    final range = ranges[index];
    final (opens, closes) = _forProfessional ? ('Starts at', 'Finishes at') : ('Opens at', 'Closes at');
    final picked = await showTimeWheelSheet(
      context,
      title: opening ? opens : closes,
      initialMinutes: opening ? range.opensMinutes : range.closesMinutes,
      allowMidnightEnd: !opening,
    );
    if (picked == null || !mounted) return;
    ranges[index] = opening ? range.copyWith(opensMinutes: picked) : range.copyWith(closesMinutes: picked);
    _setDay(weekday, ranges);
  }

  void _addRange(int weekday) {
    final ranges = [...?_draft[weekday]];
    final lastClose = ranges.isEmpty ? _defaultOpen : ranges.last.closesMinutes;
    // Suggest an hour's break then two hours of work, within the day.
    final opens = (lastClose + 60).clamp(0, 1440 - 60);
    final closes = (opens + 120).clamp(opens + 15, 1440);
    ranges.add(WorkingHoursRange(weekday: weekday, opensMinutes: opens, closesMinutes: closes));
    _setDay(weekday, ranges);
  }

  void _removeRange(int weekday, int index) => _setDay(weekday, [...?_draft[weekday]]..removeAt(index));

  static String _dayName(int weekday) => Formatters.weekdayLong(DateTime.utc(2024, 1, weekday));

  /// Problem with one day's ranges, if any.
  String? _dayError(List<WorkingHoursRange> ranges) {
    for (var i = 0; i < ranges.length; i++) {
      if (!ranges[i].isValid) {
        return _forProfessional
            ? 'The finish must be after the start.'
            : 'Closing time must be after opening time.';
      }
      for (var j = i + 1; j < ranges.length; j++) {
        if (ranges[i].overlaps(ranges[j])) return 'These times overlap.';
      }
    }
    return null;
  }

  /// Says so when a professional's day goes past the salon's opening hours.
  String? _dayNote(int weekday, List<WorkingHoursRange> ranges) {
    final salon = widget.salonHours;
    if (salon == null || ranges.isEmpty) return null;
    final open = salon.on(weekday);
    if (open.isEmpty) return "The salon is closed on ${_dayName(weekday)}s, so they can't be booked.";
    final day = WeeklySchedule(ranges);
    if (day.within(salon) == day) return null;
    return 'Only bookable while the salon is open, ${open.map((range) => range.label).join(', ')}.';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_forProfessional)
              _PresetChip(label: 'Same as the salon', onTap: widget.enabled ? _copySalonHours : null)
            else
              for (final (label, days) in const [
                ('Mon–Fri, 9–5', [1, 2, 3, 4, 5]),
                ('Mon–Sat, 9–5', [1, 2, 3, 4, 5, 6]),
                ('Every day, 9–5', [1, 2, 3, 4, 5, 6, 7]),
              ])
                _PresetChip(label: label, onTap: widget.enabled ? () => _applyPreset(days) : null),
          ],
        ),
        const SizedBox(height: 18),
        for (var day = 1; day <= 7; day++) ...[
          _DayCard(
            label: _dayName(day),
            closedLabel: _forProfessional ? 'Day off' : 'Closed',
            ranges: _draft[day] ?? const [],
            error: _dayError(_draft[day] ?? const []),
            note: _dayNote(day, _draft[day] ?? const []),
            enabled: widget.enabled,
            onToggle: (open) => _toggleDay(day, open),
            onEditTime: (index, opening) => _editTime(day, index, opening: opening),
            onAddRange: (_draft[day]?.length ?? 0) < WeeklySchedule.maxRangesPerDay ? () => _addRange(day) : null,
            onRemoveRange: (index) => _removeRange(day, index),
            onCopyToAll: () => _copyDay(day, const [1, 2, 3, 4, 5, 6, 7]),
            onCopyToWeekdays: () => _copyDay(day, const [1, 2, 3, 4, 5]),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return ActionChip(
      onPressed: onTap,
      avatar: Icon(Icons.bolt_rounded, size: 16, color: scheme.secondary),
      label: Text(label),
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: scheme.onSurface),
      backgroundColor: scheme.primary.withValues(alpha: 0.08),
      side: BorderSide.none,
      shape: const StadiumBorder(),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({
    required this.label,
    required this.closedLabel,
    required this.ranges,
    required this.error,
    required this.note,
    required this.enabled,
    required this.onToggle,
    required this.onEditTime,
    required this.onAddRange,
    required this.onRemoveRange,
    required this.onCopyToAll,
    required this.onCopyToWeekdays,
  });

  final String label;

  /// Shown beside the switch while the day is off.
  final String closedLabel;
  final List<WorkingHoursRange> ranges;
  final String? error;

  /// Something worth knowing about the day that doesn't stop it being saved.
  final String? note;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final void Function(int index, bool opening) onEditTime;
  final VoidCallback? onAddRange;
  final ValueChanged<int> onRemoveRange;
  final VoidCallback onCopyToAll;
  final VoidCallback onCopyToWeekdays;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final open = ranges.isNotEmpty;
    final muted = scheme.onSurface.withValues(alpha: 0.55);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: open ? scheme.surface : scheme.onSurface.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: error != null ? AppTheme.destructive.withValues(alpha: 0.5) : scheme.onSurface.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface),
                ),
              ),
              if (!open) Text(closedLabel, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: muted)),
              if (open)
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Copy $label hours',
                  enabled: enabled,
                  icon: Icon(Icons.copy_all_rounded, size: 20, color: muted),
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: onCopyToWeekdays, child: const Text('Copy to Mon–Fri')),
                    PopupMenuItem(value: onCopyToAll, child: const Text('Copy to every day')),
                  ],
                ),
              Switch.adaptive(value: open, onChanged: enabled ? onToggle : null),
            ],
          ),
          if (open) ...[
            for (var i = 0; i < ranges.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8, right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _TimeButton(
                        label: WorkingHoursRange.formatMinutes(ranges[i].opensMinutes),
                        semanticLabel: 'Opens at ${WorkingHoursRange.formatMinutes(ranges[i].opensMinutes)}',
                        onTap: enabled ? () => onEditTime(i, true) : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text('–', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: muted)),
                    ),
                    Expanded(
                      child: _TimeButton(
                        label: WorkingHoursRange.formatMinutes(ranges[i].closesMinutes),
                        semanticLabel: 'Closes at ${WorkingHoursRange.formatMinutes(ranges[i].closesMinutes)}',
                        onTap: enabled ? () => onEditTime(i, false) : null,
                      ),
                    ),
                    if (ranges.length > 1)
                      IconButton(
                        tooltip: 'Remove these hours',
                        onPressed: enabled ? () => onRemoveRange(i) : null,
                        icon: Icon(Icons.remove_circle_outline_rounded, size: 21, color: muted),
                      )
                    else
                      const SizedBox(width: 8),
                  ],
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  error!,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.destructive),
                ),
              )
            else if (note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6, right: 10),
                child: Text(
                  note!,
                  style: TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: scheme.secondary),
                ),
              ),
            if (onAddRange != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: enabled ? onAddRange : null,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add hours'),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.secondary,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    textStyle: const TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.label, required this.semanticLabel, required this.onTap});

  final String label;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: scheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 44,
            child: Center(
              child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: scheme.onSurface)),
            ),
          ),
        ),
      ),
    );
  }
}
