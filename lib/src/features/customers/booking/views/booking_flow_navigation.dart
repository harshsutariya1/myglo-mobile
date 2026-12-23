import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_router.dart';

/// Moves back through the booking flow to [step] (e.g. from payment to the
/// time step when the chosen time was just taken), keeping everything chosen
/// along the way.
void popBookingFlowTo(BuildContext context, AppRoute step) {
  Navigator.of(context).popUntil((route) => route.settings.name == step.name || route.isFirst);
}

/// Opens the next step of the booking flow for [providerId].
void pushBookingStep(BuildContext context, AppRoute step, String providerId) {
  context.pushNamed(step.name, pathParameters: {'id': providerId});
}

/// Leaves the booking flow for the client's Bookings tab.
///
/// The flow may have been started from a post or sheet stacked over the tabs.
/// Those aren't routes the router knows about, so going to a tab would leave
/// them covering it: close them once the tab is showing.
void leaveBookingFlowForBookings(BuildContext context) {
  final navigator = Navigator.of(context, rootNavigator: true);
  context.goNamed(AppRoute.bookings.name);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (navigator.mounted) navigator.popUntil((route) => route.settings is Page || route.isFirst);
  });
}
