import 'package:flutter/material.dart';

import '../../../../../core/routing/app_router.dart';
import '../../../provider_profile/views/widgets/section_states.dart';
import '../../models/service_selection.dart';
import '../booking_flow_navigation.dart';

/// Centres a whole-page message, scrolling when it doesn't fit.
class BookingCenteredState extends StatelessWidget {
  const BookingCenteredState({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(child: SingleChildScrollView(child: child));
}

/// The step was opened with no services chosen.
class NoServicesView extends StatelessWidget {
  const NoServicesView({super.key});

  @override
  Widget build(BuildContext context) {
    return BookingCenteredState(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SectionEmptyView(
            icon: Icons.content_cut_rounded,
            title: 'Choose your services first',
            message: 'Pick at least one service so we can find times that fit.',
          ),
          FilledButton(
            onPressed: () => popBookingFlowTo(context, AppRoute.selectServices),
            child: const Text('Choose services'),
          ),
        ],
      ),
    );
  }
}

/// The provider has paused new bookings.
class NotTakingBookingsView extends StatelessWidget {
  const NotTakingBookingsView({super.key});

  @override
  Widget build(BuildContext context) {
    return const BookingCenteredState(
      child: SectionEmptyView(
        icon: Icons.event_busy_rounded,
        title: 'Not taking bookings right now',
        message: "This provider isn't taking online bookings at the moment. Check back soon, or contact them directly.",
      ),
    );
  }
}

/// One person does a whole booking, and nobody does all of these services.
class NobodyDoesAllView extends StatelessWidget {
  const NobodyDoesAllView({super.key, required this.selection});

  final ServiceSelection selection;

  @override
  Widget build(BuildContext context) {
    return BookingCenteredState(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SectionEmptyView(
            icon: Icons.group_off_outlined,
            title: selection.count == 1 ? 'Nobody is taking bookings for this' : 'Nobody does all of these together',
            message: selection.count == 1
                ? 'Choose a different service, or check back soon.'
                : 'Different people do these services. Book them one at a time.',
          ),
          FilledButton(
            onPressed: () => popBookingFlowTo(context, AppRoute.selectServices),
            child: const Text('Change services'),
          ),
        ],
      ),
    );
  }
}
