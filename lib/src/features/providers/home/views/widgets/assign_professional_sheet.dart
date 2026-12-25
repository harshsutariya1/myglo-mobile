import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/widgets/app_avatar.dart';
import '../../../../../core/widgets/skeleton/skeletons.dart';
import '../../../../customers/provider_profile/views/widgets/section_states.dart';
import '../../../../shared/bookings/controllers/booking_controllers.dart';
import '../../../../shared/bookings/models/booking.dart';
import '../../../../shared/bookings/models/booking_failure.dart';
import '../../../../shared/professionals/models/professional.dart';

/// Gives [booking] to another professional. Returns the updated booking, or
/// null when the provider backed out.
Future<Booking?> showAssignProfessionalSheet(BuildContext context, {required Booking booking}) {
  return showModalBottomSheet<Booking>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colorScheme.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _AssignProfessionalSheet(booking: booking),
  );
}

class _AssignProfessionalSheet extends ConsumerStatefulWidget {
  const _AssignProfessionalSheet({required this.booking});

  final Booking booking;

  @override
  ConsumerState<_AssignProfessionalSheet> createState() => _AssignProfessionalSheetState();
}

class _AssignProfessionalSheetState extends ConsumerState<_AssignProfessionalSheet> {
  late String? _selected = widget.booking.professionalId;
  bool _busy = false;
  String? _error;

  Booking get _booking => widget.booking;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref.read(bookingActionsProvider).assignProfessional(_booking.id, _selected!);
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(updated);
    } on BookingFailure catch (failure) {
      if (!mounted) return;
      // Someone may have just been booked: show who is free now.
      ref.invalidate(professionalOptionsProvider(_booking.id));
      setState(() {
        _busy = false;
        _selected = _booking.professionalId;
        _error = failure.message;
      });
    }
  }

  /// Where [option] stands for this booking, and whether that's a warning.
  ({String label, bool warn}) _status(ProfessionalOption option) {
    if (option.id == _booking.professionalId) return (label: 'Has this booking', warn: false);
    if (!option.doesServices) return (label: "Doesn't do these services", warn: false);
    if (!option.isFree) return (label: 'Already booked then', warn: false);
    if (!option.isWorking) return (label: 'Not working then', warn: true);
    return (label: 'Free', warn: false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final async = ref.watch(professionalOptionsProvider(_booking.id));
    final options = async.value;
    final changed = _selected != null && _selected != _booking.professionalId;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Who takes this booking?',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: scheme.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              '${_booking.servicesSummary} · ${Formatters.dateTimeShort(_booking.startsAtLocal)}',
              style: TextStyle(fontSize: 14, height: 1.4, color: scheme.onSurface.withValues(alpha: 0.6)),
            ),
            if (_booking.professionalRequested) ...[
              const SizedBox(height: 10),
              Text(
                '${_booking.clientName} asked for ${_booking.professionalName}.',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: scheme.onSurface),
              ),
            ],
            const SizedBox(height: 14),
            if (options == null && async.hasError)
              SectionErrorView(
                title: "Your team didn't load",
                message: async.error is BookingFailure
                    ? (async.error! as BookingFailure).message
                    : describeLoadError(async.error!, subject: 'your team'),
                onRetry: () => ref.invalidate(professionalOptionsProvider(_booking.id)),
              )
            else if (options == null)
              const Shimmer(
                child: Column(
                  children: [
                    SkeletonBox(height: 64, borderRadius: 16),
                    SizedBox(height: 10),
                    SkeletonBox(height: 64, borderRadius: 16),
                  ],
                ),
              )
            else
              for (final option in options) ...[
                _OptionTile(
                  option: option,
                  status: _status(option),
                  selected: option.id == _selected,
                  onTap: _busy || !(option.canTake || option.id == _booking.professionalId)
                      ? null
                      : () => setState(() {
                            _selected = option.id;
                            _error = null;
                          }),
                ),
                const SizedBox(height: 10),
              ],
            if (_error != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.destructive),
                ),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: changed && !_busy ? _submit : null,
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.onSurface,
                  foregroundColor: scheme.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: _busy
                    ? SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: scheme.surface),
                      )
                    : const Text('Move booking'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.option, required this.status, required this.selected, required this.onTap});

  final ProfessionalOption option;
  final ({String label, bool warn}) status;
  final bool selected;

  /// Null when they can't take it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: '${option.name}, ${status.label}',
      excludeSemantics: true,
      child: Opacity(
        opacity: onTap == null && !selected ? 0.45 : 1,
        child: Material(
          color: selected ? scheme.primary.withValues(alpha: 0.08) : scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? scheme.primary : scheme.onSurface.withValues(alpha: 0.1),
              width: selected ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  AppAvatar(name: option.name, url: option.photoUrl, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: scheme.onSurface),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          status.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: status.warn ? scheme.secondary : scheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected) Icon(Icons.check_circle_rounded, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
