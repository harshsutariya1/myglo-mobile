import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myglo/src/features/customers/booking/controllers/booking_draft_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/booking_team_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/service_selection_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/controllers/provider_services_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/models/service_model.dart';
import 'package:myglo/src/features/providers/team/controllers/team_controllers.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_failure.dart';
import 'package:myglo/src/features/shared/bookings/models/working_hours.dart';
import 'package:myglo/src/features/shared/professionals/controllers/professionals_controllers.dart';
import 'package:myglo/src/features/shared/professionals/models/professional.dart';
import 'package:myglo/src/features/shared/professionals/models/professionals_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/professional_fixtures.dart';

ServiceModel _service(String id, String name) => ServiceModel(
      id: id,
      providerId: 'prov-1',
      name: name,
      description: '',
      price: 50,
      durationMinutes: 60,
      createdAt: DateTime.utc(2026, 9, 1),
    );

/// Mon–Fri 9:00 am – 5:00 pm.
final _salon = WeeklySchedule([
  for (var day = 1; day <= 5; day++) WorkingHoursRange(weekday: day, opensMinutes: 9 * 60, closesMinutes: 17 * 60),
]);

void main() {
  group('Professional', () {
    test('reads a row with services and own hours', () {
      final person = Professional.fromRow({
        'id': 'pro-1',
        'provider_id': 'prov-1',
        'name': 'Mia Moss',
        'title': null,
        'photo_url': null,
        'is_active': true,
        'is_owner': false,
        'all_services': false,
        'uses_salon_hours': false,
        'professional_services': [
          {'service_id': 'svc-1'},
          {'service_id': 'svc-2'},
        ],
        'professional_working_hours': [
          {'weekday': 1, 'opens_at': '09:00:00', 'closes_at': '12:30:00'},
        ],
      });
      expect(person.firstName, 'Mia');
      expect(person.serviceIds, {'svc-1', 'svc-2'});
      expect(person.hours!.on(1).single.closesMinutes, 12 * 60 + 30);
    });

    test('salon hours read as no hours of their own', () {
      final person = Professional.fromRow({
        'id': 'pro-1',
        'provider_id': 'prov-1',
        'name': 'Olive',
        'uses_salon_hours': true,
        'professional_services': <Object>[],
        'professional_working_hours': <Object>[],
      });
      expect(person.hours, isNull);
      expect(person.hoursWithin(_salon), _salon);
    });

    test('one person has to do every service on a booking', () {
      expect(mia.doesAll(['svc-1']), isTrue);
      expect(mia.doesAll(['svc-1', 'svc-2']), isFalse);
      expect(olive.doesAll(['svc-1', 'svc-2', 'added later']), isTrue);
    });

    test('own hours only count while the salon is open', () {
      final hours = mia.hoursWithin(_salon);
      expect(hours.on(1), [const WorkingHoursRange(weekday: 1, opensMinutes: 12 * 60, closesMinutes: 17 * 60)]);
      expect(hours.isOpenOn(3), isFalse);
      // A lunch break splits a shift that runs through it.
      final withBreak = WeeklySchedule(const [
        WorkingHoursRange(weekday: 1, opensMinutes: 9 * 60, closesMinutes: 13 * 60),
        WorkingHoursRange(weekday: 1, opensMinutes: 14 * 60, closesMinutes: 17 * 60),
      ]);
      expect(mia.hoursWithin(withBreak).on(1).map((r) => (r.opensMinutes, r.closesMinutes)), [
        (12 * 60, 13 * 60),
        (14 * 60, 17 * 60),
      ]);
    });
  });

  test('services nobody taking bookings does', () {
    final services = [_service('svc-1', 'Lash lift'), _service('svc-2', 'Lash tint')];
    expect(servicesNobodyDoes([mia, pausedZoe], services).map((s) => s.name), ['Lash tint']);
    expect(servicesNobodyDoes([mia, olive], services), isEmpty);
  });

  test('only the team bucket counts as a team photo', () {
    const base = 'https://x.supabase.co/storage/v1/object/public';
    expect(ProfessionalsRepository.photoPath('$base/professional-photos/prov-1/a.jpg?t=1'), 'prov-1/a.jpg');
    // The owner starts with their profile photo, which must never be deleted.
    expect(ProfessionalsRepository.photoPath('$base/profile-pics/prov-1.jpg'), isNull);
    expect(ProfessionalsRepository.photoPath(null), isNull);
  });

  group('BookingTeam', () {
    ProviderContainer pump(List<Professional> team) {
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          teamProvider('prov-1').overrideWith((ref) async => team),
          providerServicesProvider('prov-1').overrideWith(
            (ref) async => [_service('svc-1', 'Lash lift'), _service('svc-2', 'Lash tint')],
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(bookingTeamProvider('prov-1'), (_, _) {});
      addTearDown(subscription.close);
      return container;
    }

    Future<BookingTeam> read(ProviderContainer container) async {
      await container.read(providerServicesProvider('prov-1').future);
      await container.read(teamProvider('prov-1').future);
      return container.read(bookingTeamProvider('prov-1')).value!;
    }

    test('offers those who do the services and take bookings', () async {
      final container = pump([olive, mia, pausedZoe]);
      final services = container.read(selectedServiceIdsProvider('prov-1').notifier)..select('svc-1');
      expect((await read(container)).eligible.map((p) => p.id), ['pro-olive', 'pro-mia']);

      services.select('svc-2');
      final team = await read(container);
      expect(team.isTeam, isTrue);
      expect(team.hasChoice, isFalse);
      expect(team.certain?.id, 'pro-olive');
    });

    test('someone asked for who no longer fits is not used', () async {
      final container = pump([olive, mia]);
      container.read(selectedServiceIdsProvider('prov-1').notifier).select('svc-1');
      container.read(bookingDraftProvider('prov-1').notifier).selectProfessional('pro-mia');
      expect((await read(container)).chosen?.id, 'pro-mia');

      container.read(selectedServiceIdsProvider('prov-1').notifier).select('svc-2');
      expect((await read(container)).chosen, isNull);
    });

    test('nobody does everything', () async {
      final container = pump([mia]);
      container.read(selectedServiceIdsProvider('prov-1').notifier)
        ..select('svc-1')
        ..select('svc-2');
      expect((await read(container)).nobodyDoesAll, isTrue);
    });
  });

  test('the server refusals read as plain advice', () {
    BookingFailure failure(String key, [String? details]) =>
        BookingFailure.from(PostgrestException(message: key, details: details));
    expect(failure('professional_unavailable').code, BookingFailureCode.professionalUnavailable);
    expect(failure('no_professional_for_services').message, contains('book them separately'));
    expect(failure('professional_has_bookings', '{"count": 1}').message, contains('a booking to do'));
    expect(failure('professional_has_bookings', '{"count": 4}').message, contains('4 bookings to do'));
    expect(failure('team_full', '{"max": 30}').message, 'A team can have up to 30 people.');
    expect(failure('last_professional').isExpected, isTrue);
  });
}
