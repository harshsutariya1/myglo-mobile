import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_router.dart';
import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../controllers/booking_team_controller.dart';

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

/// Continues from the services: to choosing a professional, or straight to
/// the times for a provider who works alone. While the team is still loading
/// it opens the professional step, which moves on by itself if there's nobody
/// to choose between.
void pushStepAfterServices(BuildContext context, WidgetRef ref, String providerId) {
  final known = ref.read(teamProvider(providerId)).hasValue;
  final alone = known && !ref.read(bookingAsksWhoProvider(providerId));
  pushBookingStep(context, alone ? AppRoute.selectDateTime : AppRoute.selectProfessional, providerId);
}

/// Goes back to choosing a professional from a later step. That step wasn't
/// part of the way here if the provider only just took someone on, so then it
/// opens after the services.
void returnToProfessionalStep(BuildContext context, String providerId) {
  final router = GoRouter.of(context);
  bool isOpen(AppRoute step) => router.routerDelegate.currentConfiguration.matches.any(
        (match) => switch (match.route) {
          GoRoute(:final name) => name == step.name,
          _ => false,
        },
      );
  if (isOpen(AppRoute.selectProfessional)) {
    popBookingFlowTo(context, AppRoute.selectProfessional);
    return;
  }
  if (isOpen(AppRoute.selectServices)) popBookingFlowTo(context, AppRoute.selectServices);
  router.pushNamed(AppRoute.selectProfessional.name, pathParameters: {'id': providerId});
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
