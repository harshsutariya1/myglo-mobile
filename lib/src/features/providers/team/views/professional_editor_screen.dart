import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/skeleton/skeletons.dart';
import '../../../../core/widgets/snackbar_utils.dart';
import '../../../customers/provider_profile/views/widgets/section_states.dart';
import '../../../shared/bookings/controllers/booking_controllers.dart';
import '../../../shared/bookings/models/booking_failure.dart';
import '../../../shared/bookings/models/booking_time.dart';
import '../../../shared/bookings/models/working_hours.dart';
import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../../../shared/professionals/models/professional.dart';
import '../../business_tools/views/widgets/business_manage.dart' show timeOffSummary;
import '../../provider_profiles/controllers/provider_services_controller.dart';
import '../../provider_profiles/models/service_model.dart';
import '../../provider_profiles/views/widgets/settings_widgets.dart';
import '../../schedule/controllers/provider_schedule_controller.dart';
import '../../schedule/views/widgets/schedule_widgets.dart';
import '../controllers/team_controllers.dart';
import 'professional_hours_screen.dart';

/// Adds a professional, or edits the one with [professionalId]: their name,
/// photo, what they do and when they work, saved together.
class ProfessionalEditorScreen extends ConsumerWidget {
  const ProfessionalEditorScreen({super.key, this.professionalId});

  /// Null to add someone.
  final String? professionalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = context.colorScheme;
    final teamAsync = ref.watch(ownTeamProvider);
    final hoursAsync = ref.watch(ownWorkingHoursProvider);
    final providerId = ref.watch(currentProviderIdProvider);
    final servicesAsync = providerId == null
        ? const AsyncLoading<List<ServiceModel>>()
        : ref.watch(providerServicesProvider(providerId));
    final team = teamAsync.value;
    final hours = hoursAsync.value;
    final services = servicesAsync.value;

    if (providerId != null && team != null && hours != null && services != null) {
      final existing = team.where((person) => person.id == professionalId).firstOrNull;
      if (professionalId == null || existing != null) {
        return _ProfessionalForm(
          // The form keeps its edits while the team refreshes underneath.
          key: ValueKey(professionalId),
          providerId: providerId,
          existing: existing,
          isOnlyOne: existing != null && team.length == 1,
          services: services,
          salonHours: hours,
        );
      }
    }

    final failed = [teamAsync, hoursAsync, servicesAsync].where((async) => async.hasError && !async.hasValue);
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(professionalId == null ? 'Add professional' : 'Professional'),
      ),
      body: failed.isNotEmpty
          ? Center(
              child: SingleChildScrollView(
                child: SectionErrorView(
                  title: "This didn't load",
                  message: describeLoadError(failed.first.error!, subject: 'your team'),
                  onRetry: () {
                    ref.invalidate(teamProvider);
                    if (providerId != null) ref.invalidate(workingHoursProvider(providerId));
                    if (providerId != null) ref.invalidate(providerServicesProvider(providerId));
                  },
                ),
              ),
            )
          : team != null && professionalId != null && team.every((person) => person.id != professionalId)
              ? const Center(
                  child: SingleChildScrollView(
                    child: SectionEmptyView(
                      icon: Icons.person_off_outlined,
                      title: 'Not on your team',
                      message: 'This professional has been removed.',
                    ),
                  ),
                )
              : const _EditorSkeleton(),
    );
  }
}

class _ProfessionalForm extends ConsumerStatefulWidget {
  const _ProfessionalForm({
    super.key,
    required this.providerId,
    required this.existing,
    required this.isOnlyOne,
    required this.services,
    required this.salonHours,
  });

  final String providerId;
  final Professional? existing;

  /// The last person can't be removed.
  final bool isOnlyOne;
  final List<ServiceModel> services;
  final WeeklySchedule salonHours;

  @override
  ConsumerState<_ProfessionalForm> createState() => _ProfessionalFormState();
}

class _ProfessionalFormState extends ConsumerState<_ProfessionalForm> {
  static const _uuid = Uuid();

  final _formKey = GlobalKey<FormState>();

  /// What was there to begin with. A new professional gets their id now, so
  /// saving again after a dropped connection can't add them twice.
  late final Professional _initial =
      widget.existing ?? Professional(id: _uuid.v4(), providerId: widget.providerId, name: '');
  late final TextEditingController _name = TextEditingController(text: _initial.name);
  late final TextEditingController _title = TextEditingController(text: _initial.title ?? '');
  late String? _photoUrl = _initial.photoUrl;
  File? _newPhoto;
  late bool _active = _initial.isActive;
  late bool _allServices = _initial.allServices;
  late Set<String> _serviceIds = {..._initial.serviceIds};

  /// Their own hours, kept while "Salon hours" is chosen so switching back
  /// doesn't lose them.
  late WeeklySchedule? _ownHours = _initial.hours;
  late bool _usesSalonHours = _initial.hours == null;
  bool _showServicesError = false;
  bool _busy = false;

  bool get _isNew => widget.existing == null;

  Professional get _draft {
    final title = _title.text.trim();
    return _initial.copyWith(
      name: _name.text.trim(),
      title: title.isEmpty ? null : title,
      photoUrl: _photoUrl,
      isActive: _active,
      allServices: _allServices,
      serviceIds: _allServices ? const {} : _serviceIds,
      hours: _usesSalonHours ? null : _ownHours,
    );
  }

  bool get _dirty => _newPhoto != null || _draft != _initial;

  @override
  void initState() {
    super.initState();
    _name.addListener(_refresh);
    _title.addListener(_refresh);
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  Future<void> _pickPhoto() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked != null && mounted) setState(() => _newPhoto = File(picked.path));
    } catch (e, st) {
      AppLogger.e('Professional photo picker failed', tag: 'TeamEditor', error: e, stackTrace: st);
      if (mounted) context.showAppSnackBar("Couldn't open your photos. Check photo access in Settings.", isError: true);
    }
  }

  void _removePhoto() => setState(() {
        _newPhoto = null;
        _photoUrl = null;
      });

  Future<void> _chooseHours({required bool salon}) async {
    if (salon) {
      setState(() => _usesSalonHours = true);
      return;
    }
    if (_ownHours != null) {
      setState(() => _usesSalonHours = false);
      return;
    }
    await _editHours();
  }

  Future<void> _editHours() async {
    final edited = await ProfessionalHoursScreen.open(
      context,
      name: _draft.firstName,
      initial: _ownHours ?? widget.salonHours,
      salonHours: widget.salonHours,
    );
    if (edited == null || !mounted) return;
    setState(() {
      _ownHours = edited;
      _usesSalonHours = false;
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final servicesMissing = !_allServices && _serviceIds.isEmpty;
    setState(() => _showServicesError = servicesMissing);
    if (!(_formKey.currentState?.validate() ?? false) || servicesMissing) {
      HapticFeedback.heavyImpact();
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(teamActionsProvider).save(_draft, newPhoto: _newPhoto, previousPhotoUrl: _initial.photoUrl);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.showAppSnackBar(_isNew ? '${_draft.firstName} is on your team' : 'Changes saved');
      Navigator.of(context).pop();
    } on BookingFailure catch (failure) {
      if (mounted) {
        setState(() => _busy = false);
        context.showAppSnackBar(failure.message, isError: true);
      }
    }
  }

  Future<void> _remove() async {
    final name = _initial.firstName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove $name?'),
        content: Text("Clients won't be able to book $name any more. Past bookings stay as they are."),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Keep')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive, foregroundColor: Colors.white),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(teamActionsProvider).remove(_initial);
      if (!mounted) return;
      context.showAppSnackBar('$name was removed');
      Navigator.of(context).pop();
    } on BookingFailure catch (failure) {
      if (mounted) {
        setState(() => _busy = false);
        context.showAppSnackBar(failure.message, isError: true);
      }
    }
  }

  void _toggleService(String id, bool selected) => setState(() {
        _serviceIds = selected ? {..._serviceIds, id} : ({..._serviceIds}..remove(id));
        if (_serviceIds.isNotEmpty) _showServicesError = false;
      });

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final ownHours = _ownHours;

    return PopScope(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy) return;
        if (await confirmDiscardChanges(context) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          title: Text(_isNew ? 'Add professional' : _initial.name),
        ),
        bottomNavigationBar: SaveBar(
          label: _isNew ? 'Add to team' : 'Save changes',
          busy: _busy,
          onPressed: _isNew || _dirty ? _save : null,
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Center(
                child: _PhotoPicker(
                  name: _name.text,
                  newPhoto: _newPhoto,
                  photoUrl: _photoUrl,
                  onPick: _busy ? null : _pickPhoto,
                  onRemove: _busy || (_newPhoto == null && _photoUrl == null) ? null : _removePhoto,
                ),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _name,
                enabled: !_busy,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                inputFormatters: [LengthLimitingTextInputFormatter(Professional.maxNameLength)],
                decoration: _inputDecoration(context, label: 'Name'),
                validator: (value) => (value?.trim().isEmpty ?? true) ? 'Enter their name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _title,
                enabled: !_busy,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(Professional.maxTitleLength)],
                decoration: _inputDecoration(context, label: 'Role (optional)', hint: 'e.g. Senior stylist'),
              ),
              SettingsSection(
                title: 'Services',
                showDividers: false,
                children: [
                  RadioGroup<bool>(
                    groupValue: _allServices,
                    onChanged: (value) {
                      if (_busy || value == null) return;
                      setState(() {
                        _allServices = value;
                        _showServicesError = false;
                      });
                    },
                    child: Column(
                      children: [
                        _Choice(value: true, title: 'All services', subtitle: 'Including any you add later', enabled: !_busy),
                        _Choice(
                          value: false,
                          title: 'Only some services',
                          enabled: !_busy && widget.services.isNotEmpty,
                        ),
                      ],
                    ),
                  ),
                  if (!_allServices) ...[
                    Divider(height: 1, thickness: 1, color: scheme.onSurface.withValues(alpha: 0.06)),
                    for (final service in widget.services)
                      CheckboxListTile(
                        value: _serviceIds.contains(service.id),
                        onChanged: _busy ? null : (selected) => _toggleService(service.id, selected ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: scheme.secondary,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        title: Text(
                          service.name,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: scheme.onSurface),
                        ),
                        subtitle: Text(
                          '${Formatters.duration(service.durationMinutes)} · ${Formatters.aud(service.price)}',
                          style: TextStyle(fontSize: 13, color: scheme.onSurface.withValues(alpha: 0.55)),
                        ),
                      ),
                    if (_showServicesError)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Choose at least one service.',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.destructive,
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
              SettingsSection(
                title: 'Hours',
                showDividers: false,
                children: [
                  RadioGroup<bool>(
                    groupValue: _usesSalonHours,
                    onChanged: (value) {
                      if (!_busy && value != null) _chooseHours(salon: value);
                    },
                    child: Column(
                      children: [
                        _Choice(
                          value: true,
                          title: 'Salon hours',
                          subtitle: widget.salonHours.summary ?? 'Not set yet',
                          enabled: !_busy,
                        ),
                        _Choice(
                          value: false,
                          title: 'Their own hours',
                          subtitle: ownHours?.summary,
                          enabled: !_busy && !widget.salonHours.isEmpty,
                        ),
                      ],
                    ),
                  ),
                  if (!_usesSalonHours)
                    SettingsTile(
                      icon: Icons.schedule_rounded,
                      title: 'Edit hours',
                      onTap: _busy ? null : _editHours,
                    ),
                ],
              ),
              SettingsSection(
                title: 'Availability',
                children: [
                  if (!_isNew) _TimeOffTile(professional: _initial, enabled: !_busy),
                  SettingsTile(
                    icon: Icons.event_available_outlined,
                    title: 'Takes bookings',
                    subtitle: _active ? null : "Clients can't book them. Their appointments aren't affected.",
                    onTap: _busy ? null : () => setState(() => _active = !_active),
                    trailing: Switch.adaptive(
                      value: _active,
                      onChanged: _busy ? null : (value) => setState(() => _active = value),
                    ),
                  ),
                ],
              ),
              if (!_isNew && !widget.isOnlyOne) ...[
                const SizedBox(height: 20),
                TextButton(
                  onPressed: _busy ? null : _remove,
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.destructive,
                    minimumSize: const Size(0, 48),
                    textStyle: const TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Remove from team'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens time off for one professional, showing what's planned.
class _TimeOffTile extends ConsumerWidget {
  const _TimeOffTile({required this.professional, required this.enabled});

  final Professional professional;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timeZone =
        ref.watch(ownBookingSettingsProvider.select((s) => s.value?.timeZone)) ?? BookingTime.defaultTimeZone;
    final blocks = ref.watch(ownTimeOffProvider).value;
    return SettingsTile(
      icon: Icons.beach_access_outlined,
      title: 'Time off',
      subtitle: timeOffSummary(
        blocks == null ? null : [for (final block in blocks) if (block.appliesTo(professional.id)) block],
        timeZone: timeZone,
        now: DateTime.now(),
      ),
      onTap: enabled
          ? () => context.pushNamed(AppRoute.timeOff.name, queryParameters: {timeOffProfessionalParam: professional.id})
          : null,
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.value, required this.title, this.subtitle, required this.enabled});

  final bool value;
  final String title;
  final String? subtitle;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return RadioListTile<bool>(
      value: value,
      enabled: enabled,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      activeColor: scheme.secondary,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface.withValues(alpha: enabled ? 1 : 0.4),
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: TextStyle(fontSize: 13, color: scheme.onSurface.withValues(alpha: 0.6))),
    );
  }
}

/// Round photo (or initials) with a camera badge, and a way to remove it.
class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({
    required this.name,
    required this.newPhoto,
    required this.photoUrl,
    required this.onPick,
    required this.onRemove,
  });

  static const double _size = 104;

  final String name;
  final File? newPhoto;
  final String? photoUrl;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final photo = newPhoto;
    return Column(
      children: [
        Semantics(
          button: true,
          label: photo == null && photoUrl == null ? 'Add a photo' : 'Change photo',
          excludeSemantics: true,
          child: InkWell(
            onTap: onPick,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: _size,
              child: Stack(
                children: [
                  if (photo != null)
                    ClipOval(child: Image.file(photo, width: _size, height: _size, fit: BoxFit.cover))
                  else
                    AppAvatar(name: name, url: photoUrl, size: _size),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: scheme.onSurface,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 2.5),
                      ),
                      child: Icon(Icons.photo_camera_outlined, size: 16, color: scheme.surface),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (onRemove != null)
          TextButton(
            onPressed: onRemove,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurface.withValues(alpha: 0.6),
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 13, fontWeight: FontWeight.w700),
            ),
            child: const Text('Remove photo'),
          ),
      ],
    );
  }
}

InputDecoration _inputDecoration(BuildContext context, {required String label, String? hint}) {
  final scheme = context.colorScheme;
  final radius = BorderRadius.circular(14);
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: scheme.onSurface.withValues(alpha: 0.03),
    border: OutlineInputBorder(borderRadius: radius),
    enabledBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: scheme.onSurface.withValues(alpha: 0.1)),
    ),
    focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: scheme.primary, width: 1.5)),
  );
}

class _EditorSkeleton extends StatelessWidget {
  const _EditorSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: const [
          Center(child: SkeletonBox.circle(size: 104)),
          SizedBox(height: 18),
          SkeletonBox(height: 56, borderRadius: 14),
          SizedBox(height: 12),
          SkeletonBox(height: 56, borderRadius: 14),
          SizedBox(height: 44),
          SkeletonBox(height: 120, borderRadius: 16),
          SizedBox(height: 44),
          SkeletonBox(height: 120, borderRadius: 16),
        ],
      ),
    );
  }
}
