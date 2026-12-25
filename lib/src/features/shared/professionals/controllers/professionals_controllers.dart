import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bookings/controllers/booking_controllers.dart';
import '../models/professional.dart';
import '../models/professionals_repository.dart';

/// A provider's professionals, the owner first: everyone for the provider
/// themselves, only those taking bookings for clients.
///
/// Refreshes with the availability signal, which every change to the team
/// moves, so someone who joins, leaves or changes what they do shows up live.
final teamProvider = FutureProvider.autoDispose.family<List<Professional>, String>((ref, providerId) async {
  await ref.watch(
    bookingSettingsProvider(providerId).selectAsync((settings) => settings?.availabilityVersion),
  );
  return ref.watch(professionalsRepositoryProvider).list(providerId);
});
