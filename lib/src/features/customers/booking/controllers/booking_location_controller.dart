import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/location/address_geocoder.dart';
import '../../../../core/utils/formatters.dart';
import '../../../shared/authentication/controllers/user_profile_provider.dart';
import '../../../shared/authentication/models/profile_model.dart';
import '../../../shared/bookings/models/availability_repository.dart';
import '../../../shared/bookings/models/booking_enums.dart';
import '../../../shared/bookings/models/booking_failure.dart';
import '../../../shared/bookings/models/booking_repository.dart';
import '../../../shared/bookings/models/booking_settings.dart';
import '../../../shared/bookings/models/client_address.dart';
import 'booking_draft_controller.dart';

/// The client's recent home-visit addresses, for one-tap reuse.
final recentAddressesProvider = FutureProvider.autoDispose<List<ClientAddress>>((ref) async {
  final clientId = ref.watch(userProfileProvider.select((p) => p.value?.isCustomer == true ? p.value?.rawUser.id : null));
  if (clientId == null) return const [];
  return ref.watch(bookingRepositoryProvider).recentAddresses(clientId);
});

/// Where a provider's appointments can take place.
@immutable
class LocationChoices {
  const LocationChoices({required this.studio, required this.home, this.studioAddress = ''});

  factory LocationChoices.of(ProviderBookingSettings settings, ProfileModel provider) {
    final address = provider.addressText?.trim() ?? '';
    return LocationChoices(
      // Without an address the client wouldn't know where to go.
      studio: settings.offersStudio && address.isNotEmpty,
      home: settings.offersMobile,
      studioAddress: address,
    );
  }

  final bool studio;

  /// At the client's place.
  final bool home;
  final String studioAddress;

  bool get hasChoice => studio && home;

  /// Where the appointment will be: what the client [chose] while it's still
  /// offered, otherwise the studio first. Null when nowhere is.
  BookingLocationType? resolve(BookingLocationType? chose) => switch (chose) {
        BookingLocationType.studio when studio => chose,
        BookingLocationType.client when home => chose,
        _ when studio => BookingLocationType.studio,
        _ when home => BookingLocationType.client,
        _ => null,
      };
}

/// Checking the client's address.
@immutable
class AddressCheck {
  const AddressCheck({this.checking = false, this.problem});

  final bool checking;

  /// Why the appointment can't be at that address, in words for the client.
  final String? problem;
}

final addressCheckProvider =
    NotifierProvider.autoDispose.family<AddressCheckController, AddressCheck, String>(AddressCheckController.new);

/// Locates a home-visit address and checks it against how far the provider
/// travels, so the client hears about a problem before paying. The server
/// checks it again when booking.
class AddressCheckController extends Notifier<AddressCheck> {
  AddressCheckController(this.providerId);

  final String providerId;

  @override
  AddressCheck build() => const AddressCheck();

  void clearProblem() {
    if (state.problem != null) state = const AddressCheck();
  }

  /// Whether the appointment can be at [address]; if not, the state says why.
  /// An address that already passed isn't looked up again.
  Future<bool> check(ClientAddress address, {required String providerName, required bool studioOffered}) async {
    if (state.checking) return false;
    final draft = ref.read(bookingDraftProvider(providerId));
    if (draft.verifiedPoint != null && draft.address == address) return true;

    state = const AddressCheck(checking: true);
    String? problem;
    try {
      final point = await ref.read(addressGeocoderProvider).locate(address.geocodingQuery);
      if (!ref.mounted) return false;
      if (point == null) {
        problem = "We couldn't find that address. Check the street, suburb and postcode.";
      } else {
        final area =
            await ref.read(availabilityRepositoryProvider).checkServiceArea(providerId: providerId, point: point);
        if (!ref.mounted) return false;
        if (area.withinArea) {
          ref
              .read(bookingDraftProvider(providerId).notifier)
              .markAddressVerified(address, point, distanceKm: area.distanceKm);
        } else {
          final distance = area.distanceKm == null ? 'too far' : '${Formatters.distanceKm(area.distanceKm!)} away';
          problem = [
            'That address is $distance, outside the travel area.',
            if (area.radiusKm != null) '$providerName travels up to ${Formatters.distanceKm(area.radiusKm!)}.',
            studioOffered ? 'Choose their studio or another address.' : 'Choose another address.',
          ].join(' ');
        }
      }
    } on GeocodingUnavailableException {
      // Recorded by the geocoder.
      problem = "We couldn't check that address right now. Check your connection and try again.";
    } catch (e) {
      // Reported by the repository.
      problem = BookingFailure.from(e).message;
    }
    if (!ref.mounted) return false;
    state = AddressCheck(problem: problem);
    return problem == null;
  }
}
