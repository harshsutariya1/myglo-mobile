import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../../../shared/professionals/models/professional.dart';
import 'booking_draft_controller.dart';
import 'service_selection_controller.dart';

/// The provider's professionals, seen from one booking.
class BookingTeam {
  const BookingTeam({required this.everyone, required this.eligible, this.chosen});

  /// Everyone taking bookings.
  final List<Professional> everyone;

  /// Those who do every chosen service.
  final List<Professional> eligible;

  /// Who the client asked for, while they can do the booking; null for
  /// anyone who is free.
  final Professional? chosen;

  /// More than one person works here, so it's worth saying who.
  bool get isTeam => everyone.length > 1;

  /// The client has someone to choose between.
  bool get hasChoice => eligible.length > 1;

  /// Several people work here, but nobody does all of the chosen services.
  bool get nobodyDoesAll => everyone.isNotEmpty && eligible.isEmpty;

  /// Who the booking will be with, when that's already certain.
  Professional? get certain => chosen ?? (eligible.length == 1 ? eligible.single : null);
}

/// The [BookingTeam] for the services picked from one provider.
final bookingTeamProvider = Provider.autoDispose.family<AsyncValue<BookingTeam>, String>((ref, providerId) {
  final serviceIds = ref.watch(
    serviceSelectionProvider(providerId).select((s) => [for (final service in s.services) service.id].join(',')),
  );
  final chosenId = ref.watch(bookingDraftProvider(providerId).select((draft) => draft.professionalId));
  return ref.watch(teamProvider(providerId)).whenData((team) {
    final ids = serviceIds.isEmpty ? const <String>[] : serviceIds.split(',');
    final everyone = [for (final person in team) if (person.isActive) person];
    final eligible = [for (final person in everyone) if (person.doesAll(ids)) person];
    return BookingTeam(
      everyone: everyone,
      eligible: eligible,
      chosen: eligible.where((person) => person.id == chosenId).firstOrNull,
    );
  });
});

/// Whether booking this provider includes choosing a professional: they have
/// a team. Also true when the team couldn't be loaded, as that step is where
/// the client can try again. False until it's known.
final bookingAsksWhoProvider = Provider.autoDispose.family<bool, String>((ref, providerId) {
  final team = ref.watch(teamProvider(providerId));
  final people = team.value;
  if (people == null) return team.hasError;
  return people.where((person) => person.isActive).length > 1;
});
