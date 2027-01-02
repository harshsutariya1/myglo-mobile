import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/skeleton/skeletons.dart';
import '../../../shared/authentication/controllers/user_profile_provider.dart';
import '../../../shared/authentication/models/profile_model.dart';
import '../../../shared/bookings/controllers/booking_controllers.dart';
import '../../../shared/bookings/models/available_slot.dart';
import '../../../shared/bookings/models/booking_enums.dart';
import '../../../shared/bookings/models/booking_settings.dart';
import '../../../shared/bookings/models/booking_time.dart';
import '../../../shared/bookings/models/client_address.dart';
import '../../../shared/bookings/views/widgets/booking_summary.dart';
import '../../provider_profile/controllers/public_provider_profile_controller.dart';
import '../../provider_profile/views/widgets/provider_profile_header.dart';
import '../../provider_profile/views/widgets/section_states.dart';
import '../controllers/availability_controller.dart';
import '../controllers/booking_draft_controller.dart';
import '../controllers/booking_location_controller.dart';
import '../controllers/booking_team_controller.dart';
import '../controllers/service_selection_controller.dart';
import '../models/service_selection.dart';
import 'booking_flow_navigation.dart';
import 'widgets/address_form.dart';
import 'widgets/booking_flow_scaffold.dart';
import 'widgets/booking_flow_states.dart';
import 'widgets/booking_location_section.dart';

/// Contact numbers accepted for a booking: 8–15 digits, optional leading +.
final RegExp _phonePattern = RegExp(r'^\+?\d{8,15}$');

String? validateBookingPhone(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[\s().-]'), '');
  if (digits.isEmpty) return 'Add a number the provider can reach you on';
  if (!_phonePattern.hasMatch(digits)) return 'Enter a valid phone number';
  return null;
}

/// Everything about the booking on one page, priced line by line, plus what
/// the client still has to say: where it takes place, their contact number
/// and notes.
///
/// A home-visit address is located and checked against the provider's travel
/// radius before the client can move on.
///
/// The chosen time is checked again when the page opens, so the client
/// learns before paying if it was taken in the meantime.
class BookingReviewScreen extends ConsumerStatefulWidget {
  const BookingReviewScreen({super.key, required this.providerId});

  final String providerId;

  static const int maxNotesLength = 500;

  @override
  ConsumerState<BookingReviewScreen> createState() => _BookingReviewScreenState();
}

class _BookingReviewScreenState extends ConsumerState<BookingReviewScreen> {
  final _detailsFormKey = GlobalKey<FormState>();
  final _addressFormKey = GlobalKey<FormState>();
  final _addressProblemKey = GlobalKey();
  final _locationKey = GlobalKey();
  late final AddressFormControllers _address;
  late final TextEditingController _phone;
  late final TextEditingController _notes;

  String get _providerId => widget.providerId;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(bookingDraftProvider(_providerId));
    final profilePhone = ref.read(userProfileProvider).value?.profile.phoneNumber ?? '';
    _address = AddressFormControllers(initial: draft.address, accessNotes: draft.accessNotes);
    _phone = TextEditingController(text: draft.phone ?? profilePhone);
    _notes = TextEditingController(text: draft.notes);
  }

  @override
  void dispose() {
    _address.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  BookingDraftController get _draft => ref.read(bookingDraftProvider(_providerId).notifier);

  /// Keeps the draft in step with the form so going back and forth never
  /// loses what was typed.
  void _saveAddress() {
    _draft.setAddress(_address.address, accessNotes: _address.accessNotes.text.trim());
    ref.read(addressCheckProvider(_providerId).notifier).clearProblem();
  }

  void _useRecentAddress(ClientAddress address) {
    HapticFeedback.selectionClick();
    _address.fill(address);
    _saveAddress();
    _addressFormKey.currentState?.validate();
  }

  /// The cards open and close with the choice, which could carry the chosen
  /// one off the top of the screen: keeps the section's start in view.
  void _selectLocation(BookingLocationType type) {
    _draft.selectLocation(type);
    final section = _locationKey.currentContext;
    if (section == null) return;
    Scrollable.ensureVisible(
      section,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      duration: _scrollDuration,
      curve: Curves.easeOutCubic,
    );
  }

  Duration get _scrollDuration =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 280);

  /// Brings what needs attention into view once it's laid out.
  void _reveal(GlobalKey key, {double alignment = 0.1}) {
    HapticFeedback.heavyImpact();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: alignment,
        duration: _scrollDuration,
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _continue(BookingLocationType location, LocationChoices choices, String providerName) async {
    FocusScope.of(context).unfocus();
    final atHome = location == BookingLocationType.client;
    // Both, so every problem shows at once.
    final addressValid = !atHome || (_addressFormKey.currentState?.validate() ?? false);
    final detailsValid = _detailsFormKey.currentState?.validate() ?? false;
    if (!addressValid || !detailsValid) return _reveal(addressValid ? _detailsFormKey : _addressFormKey);

    _draft
      ..selectLocation(location)
      ..setPhone(_phone.text.trim())
      ..setNotes(_notes.text.trim());
    if (atHome) {
      _saveAddress();
      final usable = await ref
          .read(addressCheckProvider(_providerId).notifier)
          .check(_address.address, providerName: providerName, studioOffered: choices.studio);
      // Left while it was being checked.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (!usable) return _reveal(_addressProblemKey, alignment: 0.5);
      HapticFeedback.lightImpact();
    }
    pushBookingStep(context, AppRoute.bookingPayment, _providerId);
  }

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(serviceSelectionProvider(_providerId));
    final draft = ref.watch(bookingDraftProvider(_providerId));
    final settingsAsync = ref.watch(bookingSettingsProvider(_providerId));
    final providerAsync = ref.watch(publicProviderProfileProvider(_providerId));
    final settings = settingsAsync.value;
    final provider = providerAsync.value;
    final check = ref.watch(addressCheckProvider(_providerId));
    final slot = draft.slot;
    final providerName = provider == null ? null : providerDisplayName(provider);
    final choices = settings == null || provider == null ? null : LocationChoices.of(settings, provider);
    final location = choices?.resolve(draft.locationType);
    final complete = selection.isNotEmpty && slot != null;

    return BookingFlowScaffold(
      providerId: _providerId,
      step: BookingStep.review,
      title: 'Review',
      subtitle: providerName,
      footer: BookingFooter(
        actionLabel: 'Continue to payment',
        busy: check.checking,
        onAction: complete && choices != null && location != null && providerName != null
            ? () => _continue(location, choices, providerName)
            : null,
        summary: BookingFooterSummary(caption: 'Total', value: Formatters.audCents(selection.totalCents)),
      ),
      body: switch ((settingsAsync, providerAsync)) {
        _ when !complete => _IncompleteView(selection: selection),
        _ when settings != null && provider != null && choices != null =>
          _buildReview(context, selection, slot, settings, provider, choices, location, check),
        (AsyncError(:final error), _) || (_, AsyncError(:final error)) => BookingCenteredState(
            child: SectionErrorView(
              title: "Your booking didn't load",
              message: describeLoadError(error, subject: "this provider's details"),
              onRetry: () {
                ref.invalidate(bookingSettingsProvider(_providerId));
                ref.invalidate(publicProviderProfileProvider(_providerId));
              },
            ),
          ),
        _ => const _ReviewSkeleton(),
      },
    );
  }

  Widget _buildReview(
    BuildContext context,
    ServiceSelection selection,
    AvailableSlot slot,
    ProviderBookingSettings settings,
    ProfileModel provider,
    LocationChoices choices,
    BookingLocationType? location,
    AddressCheck check,
  ) {
    final providerName = providerDisplayName(provider);
    // Not a lazy list: fields scrolled out of sight must still be validated.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SlotStillFree(providerId: _providerId, slot: slot, selection: selection),
          Row(
            children: [
              AppAvatar(name: providerName, url: provider.profilePic, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  providerName,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: context.colorScheme.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          const BookingSectionLabel('Appointment'),
          _AppointmentCard(
            slot: slot,
            selection: selection,
            settings: settings,
            team: ref.watch(bookingTeamProvider(_providerId)).value,
            onChangeTime: () => popBookingFlowTo(context, AppRoute.selectDateTime),
            onChangeProfessional: () => returnToProfessionalStep(context, _providerId),
          ),
          const SizedBox(height: 22),
          BookingSectionLabel('Location', key: _locationKey),
          BookingLocationSection(
            choices: choices,
            selected: location,
            onSelected: _selectLocation,
            providerName: providerName,
            studioPoint: provider.location,
            travelRadiusKm: settings.travelRadiusKm,
            recentAddresses: ref.watch(recentAddressesProvider).value ?? const [],
            onUseRecent: _useRecentAddress,
            addressFormKey: _addressFormKey,
            address: _address,
            onAddressChanged: _saveAddress,
            check: check,
            problemKey: _addressProblemKey,
          ),
          const SizedBox(height: 22),
          const BookingSectionLabel('Your details'),
          Form(
            key: _detailsFormKey,
            child: BookingSectionCard(
              child: Column(
                children: [
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s()-]'))],
                    validator: validateBookingPhone,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    textInputAction: TextInputAction.next,
                    decoration: _inputDecoration(
                      context,
                      label: 'Mobile number',
                      hint: '04XX XXX XXX',
                      icon: Icons.phone_iphone_rounded,
                      helper: 'Shared with $providerName for this booking only',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _notes,
                    maxLines: 4,
                    minLines: 2,
                    maxLength: BookingReviewScreen.maxNotesLength,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _inputDecoration(
                      context,
                      label: 'Notes (optional)',
                      hint: 'Allergies, preferences, anything they should know',
                      icon: Icons.edit_note_rounded,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          BookingSectionLabel(
            'Price',
            trailing: TextButton(
              onPressed: () => popBookingFlowTo(context, AppRoute.selectServices),
              style: TextButton.styleFrom(
                foregroundColor: context.colorScheme.secondary,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Edit services'),
            ),
          ),
          BookingSectionCard(
            child: PriceBreakdown(
              lines: [
                for (final service in selection.services)
                  (
                    label: service.name,
                    detail: Formatters.duration(service.durationMinutes),
                    cents: (service.price * 100).round(),
                  ),
              ],
              totalCents: selection.totalCents,
            ),
          ),
        ],
      ),
    );
  }
}

InputDecoration _inputDecoration(
  BuildContext context, {
  required String label,
  String? hint,
  required IconData icon,
  String? helper,
}) {
  final scheme = context.colorScheme;
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    helperMaxLines: 2,
    prefixIcon: Icon(icon, size: 20),
    filled: true,
    fillColor: scheme.onSurface.withValues(alpha: 0.025),
    border: border(scheme.onSurface.withValues(alpha: 0.1)),
    enabledBorder: border(scheme.onSurface.withValues(alpha: 0.1)),
    focusedBorder: border(scheme.primary, 1.6),
    errorBorder: border(scheme.error),
    focusedErrorBorder: border(scheme.error, 1.6),
  );
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({
    required this.slot,
    required this.selection,
    required this.settings,
    required this.team,
    required this.onChangeTime,
    required this.onChangeProfessional,
  });

  final AvailableSlot slot;
  final ServiceSelection selection;
  final ProviderBookingSettings settings;

  /// Null while loading: who it's with is then left out.
  final BookingTeam? team;
  final VoidCallback onChangeTime;
  final VoidCallback onChangeProfessional;

  @override
  Widget build(BuildContext context) {
    final divider = Divider(height: 26, thickness: 1, color: context.colorScheme.onSurface.withValues(alpha: 0.07));

    return BookingSectionCard(
      child: Column(
        children: [
          BookingDetailRow(
            icon: Icons.calendar_today_rounded,
            title: Formatters.dateLong(slot.local, currentYear: BookingTime.todayIn(settings.timeZone).year),
            subtitle: Formatters.timeRange(slot.local, slot.localEnd(selection.totalMinutes)),
            onChange: onChangeTime,
          ),
          if (team case final team? when team.isTeam) ...[
            divider,
            _ProfessionalRow(team: team, onChange: team.hasChoice ? onChangeProfessional : null),
          ],
          divider,
          BookingDetailRow(
            icon: Icons.timelapse_rounded,
            title: Formatters.duration(selection.totalMinutes),
            subtitle: selection.countLabel,
          ),
        ],
      ),
    );
  }
}

/// Who the booking is with, or that anyone free will take it.
class _ProfessionalRow extends StatelessWidget {
  const _ProfessionalRow({required this.team, required this.onChange});

  final BookingTeam team;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final person = team.certain;
    if (person == null) {
      return BookingDetailRow(
        icon: Icons.groups_outlined,
        title: 'Anyone who is free',
        onChange: onChange,
      );
    }
    return BookingDetailRow(
      icon: Icons.person_outline_rounded,
      leading: AppAvatar(name: person.name, url: person.photoUrl, size: BookingDetailRow.leadingSize),
      title: person.name,
      subtitle: person.title,
      onChange: onChange,
    );
  }
}

/// Re-checks the chosen time when the review opens and warns if it went.
class _SlotStillFree extends ConsumerWidget {
  const _SlotStillFree({required this.providerId, required this.slot, required this.selection});

  final String providerId;
  final AvailableSlot slot;
  final ServiceSelection selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = SlotRequest(
      providerId: providerId,
      serviceIds: [for (final service in selection.services) service.id],
      from: slot.day,
      to: slot.day,
      professionalId: ref.watch(bookingDraftProvider(providerId).select((draft) => draft.professionalId)),
    );
    final day = ref.watch(availableSlotsProvider(request)).value;
    if (day == null || day.contains(slot)) return const SizedBox.shrink();
    // It may be this very booking that took it (see BookingDraftController.mayBeBooked).
    if (ref.watch(bookingDraftProvider(providerId).notifier).mayBeBooked) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(
            color: AppTheme.destructive.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const Icon(Icons.event_busy_rounded, color: AppTheme.destructive, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'This time is no longer available.',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.colorScheme.onSurface),
                ),
              ),
              TextButton(
                onPressed: () {
                  ref.read(bookingDraftProvider(providerId).notifier).clearSlot();
                  popBookingFlowTo(context, AppRoute.selectDateTime);
                },
                style: TextButton.styleFrom(foregroundColor: AppTheme.destructive),
                child: const Text('Pick another'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IncompleteView extends StatelessWidget {
  const _IncompleteView({required this.selection});

  final ServiceSelection selection;

  @override
  Widget build(BuildContext context) {
    final (target, label) = selection.isEmpty
        ? (AppRoute.selectServices, 'Choose services')
        : (AppRoute.selectDateTime, 'Choose a time');
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SectionEmptyView(
              icon: Icons.checklist_rounded,
              title: 'A few details are missing',
              message: 'Finish the earlier steps to review your booking.',
            ),
            FilledButton(onPressed: () => popBookingFlowTo(context, target), child: Text(label)),
          ],
        ),
      ),
    );
  }
}

class _ReviewSkeleton extends StatelessWidget {
  const _ReviewSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: const [
          Row(
            children: [
              SkeletonBox.circle(size: 52),
              SizedBox(width: 14),
              Expanded(child: SkeletonText(style: TextStyle(fontSize: 19), widthFactor: 0.6)),
            ],
          ),
          SizedBox(height: 22),
          SkeletonBox(height: 220, borderRadius: 20),
          SizedBox(height: 22),
          SkeletonBox(height: 200, borderRadius: 20),
        ],
      ),
    );
  }
}
