import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/app_logger.dart';
import '../../../shared/authentication/controllers/user_profile_provider.dart';
import '../../../shared/bookings/models/booking_failure.dart';
import '../../../shared/professionals/controllers/professionals_controllers.dart';
import '../../../shared/professionals/models/professional.dart';
import '../../../shared/professionals/models/professionals_repository.dart';
import '../../provider_profiles/models/service_model.dart';
import '../../schedule/controllers/provider_schedule_controller.dart';

/// Everyone on the signed-in provider's team, the owner first, including
/// anyone not taking bookings.
final ownTeamProvider = FutureProvider.autoDispose<List<Professional>>((ref) async {
  final providerId = ref.watch(currentProviderIdProvider);
  if (providerId == null) return const [];
  return ref.watch(teamProvider(providerId).future);
});

/// Services nobody taking bookings does, so clients can't book them.
List<ServiceModel> servicesNobodyDoes(List<Professional> team, List<ServiceModel> services) => [
      for (final service in services)
        if (!team.any((person) => person.isActive && person.does(service.id))) service,
    ];

/// Changes to the signed-in provider's team. Each method throws a
/// [BookingFailure] with a message ready to show.
final teamActionsProvider = Provider<TeamActions>(TeamActions.new);

class TeamActions {
  TeamActions(this._ref);

  final Ref _ref;

  ProfessionalsRepository get _repository => _ref.read(professionalsRepositoryProvider);

  String _providerId() {
    final user = _ref.read(userProfileProvider).value;
    if (user == null || !user.isProvider) throw const BookingFailure(BookingFailureCode.providersOnly);
    return user.rawUser.id;
  }

  /// Adds or updates [professional]. [newPhoto] replaces their photo;
  /// [previousPhotoUrl] is deleted once nothing shows it.
  Future<void> save(Professional professional, {File? newPhoto, String? previousPhotoUrl}) => _guard(() async {
        final providerId = _providerId();
        String? uploaded;
        try {
          if (newPhoto != null) uploaded = await _repository.uploadPhoto(providerId, newPhoto);
          final photoUrl = uploaded ?? professional.photoUrl;
          await _repository.save(professional.copyWith(photoUrl: photoUrl));
          if (previousPhotoUrl != photoUrl) await _repository.deletePhoto(previousPhotoUrl);
        } catch (_) {
          await _repository.deletePhoto(uploaded);
          rethrow;
        }
        _ref.invalidate(teamProvider(providerId));
      });

  Future<void> remove(Professional professional) => _guard(() async {
        await _repository.delete(professional.id);
        await _repository.deletePhoto(professional.photoUrl);
        _ref.invalidate(teamProvider(_providerId()));
      });

  /// Sets who does [serviceId], among those who don't do every service.
  Future<void> setServiceProfessionals(String serviceId, Iterable<String> professionalIds) => _guard(() async {
        await _repository.setServiceProfessionals(serviceId, professionalIds);
        _ref.invalidate(teamProvider(_providerId()));
      });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e, st) {
      if (e is! BookingFailure) AppLogger.w('Team change failed', tag: 'TeamActions', error: e, stackTrace: st);
      throw BookingFailure.from(e);
    }
  }
}
