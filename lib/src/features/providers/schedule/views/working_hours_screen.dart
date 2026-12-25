import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/skeleton/skeletons.dart';
import '../../../../core/widgets/snackbar_utils.dart';
import '../../../customers/provider_profile/views/widgets/section_states.dart';
import '../../../shared/bookings/models/booking_failure.dart';
import '../../../shared/bookings/models/working_hours.dart';
import '../controllers/provider_schedule_controller.dart';
import 'widgets/schedule_widgets.dart';
import 'widgets/weekly_hours_editor.dart';

/// Weekly opening hours. Clients can only pick start times inside them
/// (minus bookings, time off and buffers), whoever they book. Saved in one
/// transaction.
class WorkingHoursScreen extends ConsumerStatefulWidget {
  const WorkingHoursScreen({super.key});

  @override
  ConsumerState<WorkingHoursScreen> createState() => _WorkingHoursScreenState();
}

class _WorkingHoursScreenState extends ConsumerState<WorkingHoursScreen> {
  /// What's saved, once loaded, and the edited week.
  WeeklySchedule? _saved;
  WeeklySchedule? _draft;

  /// Restarts the editor from what was saved.
  int _revision = 0;
  bool _saving = false;

  bool get _dirty => _saved != _draft;

  void _load(WeeklySchedule schedule) {
    _saved = schedule;
    _draft = schedule;
    _revision++;
  }

  Future<void> _save() async {
    final schedule = _draft!;
    if (schedule.validationError != null) return;
    setState(() => _saving = true);
    try {
      final saved = await ref.read(providerScheduleActionsProvider).saveWorkingHours(schedule);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _load(saved));
      context.showAppSnackBar('Working hours saved');
    } on BookingFailure catch (failure) {
      if (mounted) context.showAppSnackBar(failure.message, isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final async = ref.watch(ownWorkingHoursProvider);
    if (_saved == null && async.value != null) _load(async.value!);
    final error = _draft?.validationError;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmDiscardChanges(context) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          title: const Text('Working hours'),
        ),
        bottomNavigationBar: _saved == null
            ? null
            : SaveBar(
                label: 'Save working hours',
                busy: _saving,
                message: error,
                onPressed: _dirty && error == null ? _save : null,
              ),
        body: switch (_saved) {
          null when async.hasError => Center(
              child: SingleChildScrollView(
                child: SectionErrorView(
                  title: "Hours didn't load",
                  message: describeLoadError(async.error!, subject: 'your working hours'),
                  onRetry: () => ref.invalidate(ownWorkingHoursProvider),
                ),
              ),
            ),
          null => const _HoursSkeleton(),
          final saved => ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                WeeklyHoursEditor(
                  key: ValueKey(_revision),
                  initial: saved,
                  enabled: !_saving,
                  onChanged: (week) => setState(() => _draft = week),
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 17, color: scheme.onSurface.withValues(alpha: 0.5)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "Changing your hours doesn't affect bookings already made. To block out a holiday or a "
                        'single day, add time off instead.',
                        style: TextStyle(fontSize: 13, height: 1.45, color: scheme.onSurface.withValues(alpha: 0.6)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
        },
      ),
    );
  }
}

class _HoursSkeleton extends StatelessWidget {
  const _HoursSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          const SkeletonText(style: TextStyle(fontSize: 14, height: 1.45), widthFactor: 0.9),
          const SizedBox(height: 18),
          for (var i = 0; i < 7; i++) ...[
            const SkeletonBox(height: 104, borderRadius: 18),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}
