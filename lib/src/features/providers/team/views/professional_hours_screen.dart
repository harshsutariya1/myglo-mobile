import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../shared/bookings/models/working_hours.dart';
import '../../schedule/views/widgets/schedule_widgets.dart';
import '../../schedule/views/widgets/weekly_hours_editor.dart';

/// Edits one professional's own weekly hours and returns them, or null when
/// the provider backs out. They're saved with the rest of the professional.
class ProfessionalHoursScreen extends StatefulWidget {
  const ProfessionalHoursScreen({super.key, required this.name, required this.initial, required this.salonHours});

  /// Whose hours, once they have a name.
  final String name;
  final WeeklySchedule initial;
  final WeeklySchedule salonHours;

  static Future<WeeklySchedule?> open(
    BuildContext context, {
    required String name,
    required WeeklySchedule initial,
    required WeeklySchedule salonHours,
  }) {
    return Navigator.of(context).push<WeeklySchedule>(
      MaterialPageRoute(
        builder: (_) => ProfessionalHoursScreen(name: name, initial: initial, salonHours: salonHours),
      ),
    );
  }

  @override
  State<ProfessionalHoursScreen> createState() => _ProfessionalHoursScreenState();
}

class _ProfessionalHoursScreenState extends State<ProfessionalHoursScreen> {
  late WeeklySchedule _week = widget.initial;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final error = _week.isEmpty ? 'Choose at least one day they work.' : _week.validationError;
    return PopScope(
      canPop: _week == widget.initial,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmDiscardChanges(context) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          title: Text(widget.name.isEmpty ? 'Their hours' : "${widget.name}'s hours"),
        ),
        bottomNavigationBar: SaveBar(
          label: 'Done',
          message: error,
          onPressed: error == null ? () => Navigator.of(context).pop(_week) : null,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            WeeklyHoursEditor(
              initial: widget.initial,
              salonHours: widget.salonHours,
              onChanged: (week) => setState(() => _week = week),
            ),
          ],
        ),
      ),
    );
  }
}
