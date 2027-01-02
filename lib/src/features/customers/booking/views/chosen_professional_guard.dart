import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/snackbar_utils.dart';
import '../controllers/booking_draft_controller.dart';
import '../controllers/booking_team_controller.dart';
import '../controllers/checkout_controller.dart';

/// For the steps that stay open under later ones and keep watching the
/// provider: lets go of a professional who can't do the booking any more.
mixin ChosenProfessionalGuard<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String get bookingProviderId;

  /// Whether the client's own booking may be what took the chosen time. These
  /// steps stay open under the payment step, so they see that happen.
  bool get bookingChosenTime {
    if (ref.read(bookingDraftProvider(bookingProviderId).notifier).mayBeBooked) return true;
    final checkout = checkoutControllerProvider(bookingProviderId);
    return ref.exists(checkout) && ref.read(checkout).handlesSlot;
  }

  /// Goes back to anyone who is free when the professional the client asked
  /// for stopped taking bookings, or doesn't do the services now chosen.
  void dropUnavailableProfessional(BookingTeam? team) {
    final draft = bookingDraftProvider(bookingProviderId);
    final id = ref.read(draft).professionalId;
    if (team == null || id == null || team.chosen != null || bookingChosenTime) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ref.read(draft).professionalId != id) return;
      ref.read(draft.notifier).selectProfessional(null);
      final name = team.everyone.where((person) => person.id == id).firstOrNull?.firstName ?? 'That professional';
      context.showAppSnackBar("$name can't do this booking, so we're showing everyone who can.");
    });
  }
}
