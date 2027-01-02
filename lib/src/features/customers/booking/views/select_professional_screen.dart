import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../shared/bookings/controllers/booking_controllers.dart';
import '../../../shared/bookings/views/widgets/booking_summary.dart';
import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../../../shared/professionals/models/professional.dart';
import '../../provider_profile/controllers/public_provider_profile_controller.dart';
import '../../provider_profile/views/widgets/provider_profile_header.dart';
import '../controllers/booking_draft_controller.dart';
import '../controllers/booking_team_controller.dart';
import '../controllers/service_selection_controller.dart';
import '../models/service_selection.dart';
import 'booking_flow_navigation.dart';
import 'chosen_professional_guard.dart';
import 'widgets/booking_flow_scaffold.dart';
import 'widgets/booking_flow_states.dart';
import 'widgets/professional_option_tile.dart';

/// Step 2, for providers with a team: who the booking is with, or anyone who
/// is free. The times on the next step are theirs.
///
/// One person does a whole booking, so those who don't do every chosen
/// service are listed last with what they don't do. The list is live: people
/// who join, leave or change what they do show up while the client decides.
class SelectProfessionalScreen extends ConsumerStatefulWidget {
  const SelectProfessionalScreen({super.key, required this.providerId});

  final String providerId;

  @override
  ConsumerState<SelectProfessionalScreen> createState() => _SelectProfessionalScreenState();
}

class _SelectProfessionalScreenState extends ConsumerState<SelectProfessionalScreen> with ChosenProfessionalGuard {
  /// The client has seen this step, so it stays even if the team shrinks to
  /// one while they're in the flow.
  bool _shown = false;
  bool _skipping = false;

  String get _providerId => widget.providerId;

  @override
  String get bookingProviderId => _providerId;

  /// The provider turned out to work alone: on to the times, in place of this
  /// step so going back doesn't land here.
  void _skip() {
    if (_skipping) return;
    _skipping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        context.pushReplacementNamed(AppRoute.selectDateTime.name, pathParameters: {'id': _providerId});
      } else {
        _skipping = false;
      }
    });
  }

  void _select(String? id) => ref.read(bookingDraftProvider(_providerId).notifier).selectProfessional(id);

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(serviceSelectionProvider(_providerId));
    final provider = ref.watch(publicProviderProfileProvider(_providerId)).value;
    final settings = ref.watch(bookingSettingsProvider(_providerId)).value;
    final teamAsync = ref.watch(bookingTeamProvider(_providerId));
    final team = teamAsync.value;
    final paused = settings != null && !settings.takesNewBookings;
    dropUnavailableProfessional(team);

    if (team != null && selection.isNotEmpty && !paused) {
      if (team.isTeam) {
        _shown = true;
      } else if (!_shown) {
        _skip();
      }
    }

    final failed = team == null && teamAsync.hasError && !teamAsync.isLoading;
    final canContinue = failed || (team != null && _shown && team.eligible.isNotEmpty);

    return BookingFlowScaffold(
      providerId: _providerId,
      step: BookingStep.professional,
      title: 'Choose a professional',
      subtitle: provider == null ? null : providerDisplayName(provider),
      footer: selection.isEmpty || paused || (team != null && team.nobodyDoesAll)
          ? null
          : BookingFooter(
              actionLabel: 'Continue',
              onAction: canContinue ? () => pushBookingStep(context, AppRoute.selectDateTime, _providerId) : null,
              summary: BookingFooterSummary(
                caption: '${selection.countLabel} · ${Formatters.duration(selection.totalMinutes)}',
                value: canContinue ? team?.certain?.name ?? anyProfessionalLabel : '…',
              ),
            ),
      body: switch (team) {
        _ when selection.isEmpty => const NoServicesView(),
        _ when paused => const NotTakingBookingsView(),
        null when failed => _TeamNotLoaded(onRetry: () => ref.invalidate(teamProvider(_providerId))),
        null => const ProfessionalOptionsSkeleton(),
        _ when !_shown => const ProfessionalOptionsSkeleton(),
        _ when team.nobodyDoesAll => NobodyDoesAllView(selection: selection),
        _ => _buildTeam(context, team, selection),
      },
    );
  }

  Widget _buildTeam(BuildContext context, BookingTeam team, ServiceSelection selection) {
    final selectedId = team.certain?.id;
    final others = [for (final person in team.everyone) if (!team.eligible.contains(person)) person];
    final tiles = [
      if (team.hasChoice)
        ProfessionalOptionTile.anyone(
          detail: 'Most times to choose from',
          selected: selectedId == null,
          onSelected: () => _select(null),
        ),
      for (final person in team.eligible)
        ProfessionalOptionTile.person(
          person,
          key: ValueKey(person.id),
          selected: person.id == selectedId,
          onSelected: () => _select(person.id),
        ),
      for (final person in others)
        ProfessionalOptionTile.person(
          person,
          key: ValueKey(person.id),
          detail: _missingServices(person, selection),
          selected: false,
          onSelected: null,
        ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      itemCount: tiles.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, index) => tiles[index],
    );
  }

  /// `Doesn't do Lash tint`: why [person] can't take the booking.
  String _missingServices(Professional person, ServiceSelection selection) {
    final missing = [for (final service in selection.services) if (!person.does(service.id)) service.name];
    return switch (missing) {
      [final one] => "Doesn't do $one",
      [final one, final two] => "Doesn't do $one or $two",
      _ => "Doesn't do ${missing.length} of these services",
    };
  }
}

/// The team didn't load. Booking still works, with anyone who is free.
class _TeamNotLoaded extends StatelessWidget {
  const _TeamNotLoaded({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const BookingNotice(
          icon: Icons.groups_outlined,
          color: AppTheme.destructive,
          title: "The team didn't load",
          body: 'Try again, or continue with anyone who is free.',
        ),
        const SizedBox(height: 12),
        ProfessionalOptionTile.anyone(selected: true, onSelected: () {}),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Try again'),
            style: TextButton.styleFrom(foregroundColor: context.colorScheme.secondary),
          ),
        ),
      ],
    );
  }
}
