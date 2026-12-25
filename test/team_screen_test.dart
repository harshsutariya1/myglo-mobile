import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myglo/src/core/routing/app_router.dart';
import 'package:myglo/src/core/theme/app_theme.dart';
import 'package:myglo/src/features/providers/provider_profiles/controllers/provider_services_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/models/service_model.dart';
import 'package:myglo/src/features/providers/schedule/controllers/provider_schedule_controller.dart';
import 'package:myglo/src/features/providers/schedule/models/time_off.dart';
import 'package:myglo/src/features/providers/schedule/views/time_off_screen.dart';
import 'package:myglo/src/features/providers/team/controllers/team_controllers.dart';
import 'package:myglo/src/features/providers/team/views/professional_editor_screen.dart';
import 'package:myglo/src/features/providers/team/views/team_screen.dart';
import 'package:myglo/src/features/shared/authentication/controllers/user_profile_provider.dart';
import 'package:myglo/src/features/shared/authentication/models/profile_model.dart';
import 'package:myglo/src/features/shared/authentication/models/user_role.dart';
import 'package:myglo/src/features/shared/bookings/controllers/booking_controllers.dart';
import 'package:myglo/src/features/shared/bookings/models/booking.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_failure.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_repository.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_settings.dart';
import 'package:myglo/src/features/shared/bookings/models/working_hours.dart';
import 'package:myglo/src/features/shared/professionals/controllers/professionals_controllers.dart';
import 'package:myglo/src/features/shared/professionals/models/professional.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/professional_fixtures.dart';

ServiceModel _service(String id, String name) => ServiceModel(
      id: id,
      providerId: 'prov-1',
      name: name,
      description: '',
      price: 85,
      durationMinutes: 70,
      createdAt: DateTime.utc(2026, 9, 1),
    );

final _salonHours = WeeklySchedule([
  for (var day = 1; day <= 5; day++) WorkingHoursRange(weekday: day, opensMinutes: 9 * 60, closesMinutes: 17 * 60),
]);

class _FakeTeamActions implements TeamActions {
  final saved = <Professional>[];
  final removed = <String>[];
  BookingFailure? failure;

  @override
  Future<void> save(Professional professional, {File? newPhoto, String? previousPhotoUrl}) async {
    if (failure != null) throw failure!;
    saved.add(professional);
  }

  @override
  Future<void> remove(Professional professional) async {
    if (failure != null) throw failure!;
    removed.add(professional.id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSchedule implements ProviderScheduleActions {
  final timeOff = <String?>[];

  @override
  Future<TimeOffBlock> addTimeOff({
    required DateTime startsAt,
    required DateTime endsAt,
    String? reason,
    String? professionalId,
  }) async {
    timeOff.add(professionalId);
    return TimeOffBlock(id: 'new', startsAt: startsAt, endsAt: endsAt, professionalId: professionalId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoClashes implements BookingRepository {
  final asked = <String?>[];

  @override
  Future<List<Booking>> activeBookingsBetween({
    required String providerId,
    String? professionalId,
    required DateTime start,
    required DateTime end,
  }) async {
    asked.add(professionalId);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(
  WidgetTester tester, {
  required String location,
  List<Professional>? team,
  _FakeTeamActions? actions,
  _FakeSchedule? schedule,
  _NoClashes? bookings,
  List<TimeOffBlock> timeOff = const [],
}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: AppRoute.team.path,
        name: AppRoute.team.name,
        builder: (_, _) => const TeamScreen(),
        routes: [
          GoRoute(
            path: AppRoute.addProfessional.path,
            name: AppRoute.addProfessional.name,
            builder: (_, _) => const ProfessionalEditorScreen(),
          ),
          GoRoute(
            path: AppRoute.editProfessional.path,
            name: AppRoute.editProfessional.name,
            builder: (_, state) => ProfessionalEditorScreen(professionalId: state.pathParameters['professionalId']),
          ),
        ],
      ),
      GoRoute(
        path: AppRoute.timeOff.path,
        name: AppRoute.timeOff.name,
        builder: (_, state) => TimeOffScreen(professionalId: state.uri.queryParameters[timeOffProfessionalParam]),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        userProfileProvider.overrideWith(
          (ref) async => AppUserProfile(
            rawUser: User(
              id: 'prov-1',
              appMetadata: const {},
              userMetadata: const {},
              aud: 'authenticated',
              createdAt: DateTime.utc(2026).toIso8601String(),
            ),
            role: UserRole.provider,
            profile: const ProfileModel(id: 'prov-1', role: UserRole.provider),
          ),
        ),
        teamProvider.overrideWith((ref, id) async => team ?? [olive, mia]),
        teamActionsProvider.overrideWithValue(actions ?? _FakeTeamActions()),
        providerScheduleActionsProvider.overrideWithValue(schedule ?? _FakeSchedule()),
        bookingRepositoryProvider.overrideWithValue(bookings ?? _NoClashes()),
        bookingSettingsProvider.overrideWith((ref, id) => Stream.value(const ProviderBookingSettings(providerId: 'prov-1'))),
        workingHoursProvider.overrideWith((ref, id) async => _salonHours),
        ownTimeOffProvider.overrideWith((ref) async => timeOff),
        providerServicesProvider.overrideWith(
          (ref, id) async => [_service('svc-1', 'Lash lift'), _service('svc-2', 'Lash tint')],
        ),
      ],
      child: MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Team', () {
    testWidgets('lists everyone with what they do and when', (tester) async {
      await _pump(tester, location: '/schedule/team', team: [olive, mia, pausedZoe]);

      expect(find.text('Olive Owens'), findsOneWidget);
      expect(find.text('Mia Moss'), findsOneWidget);
      expect(find.text('Lash artist'), findsOneWidget);
      expect(find.text('1 of 2 services'), findsOneWidget);
      expect(find.textContaining('Mon, Tue · 12:00 pm'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.textContaining('Nobody does'), findsNothing);
    });

    testWidgets('warns about services nobody does', (tester) async {
      await _pump(tester, location: '/schedule/team', team: [mia]);
      expect(find.text("Nobody does this service, so it can't be booked"), findsOneWidget);
      expect(find.text('Lash tint'), findsOneWidget);
    });

    testWidgets('warns when nobody is taking bookings', (tester) async {
      await _pump(tester, location: '/schedule/team', team: const [pausedZoe]);
      expect(find.text('Nobody is taking bookings'), findsOneWidget);
    });
  });

  group('Adding a professional', () {
    testWidgets('needs a name, and a service when not doing all', (tester) async {
      final actions = _FakeTeamActions();
      await _pump(tester, location: '/schedule/team/new', actions: actions);

      await tester.tap(find.text('Add to team'));
      await tester.pumpAndSettle();
      expect(find.text('Enter their name'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Name'), '  Zoe  ');
      await _scrollTo(tester, find.text('Only some services'));
      await tester.tap(find.text('Only some services'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to team'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Choose at least one service.'));
      expect(actions.saved, isEmpty);

      await tester.tap(find.text('Lash tint'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to team'));
      await tester.pumpAndSettle();
      final saved = actions.saved.single;
      expect(saved.name, 'Zoe');
      expect(saved.allServices, isFalse);
      expect(saved.serviceIds, {'svc-2'});
      expect(saved.hours, isNull);
      expect(saved.id, isNotEmpty);
    });

    testWidgets('a failed save keeps the form, and the retry is the same person', (tester) async {
      final actions = _FakeTeamActions()..failure = const BookingFailure(BookingFailureCode.offline);
      await _pump(tester, location: '/schedule/team/new', actions: actions);
      await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Zoe');
      await tester.tap(find.text('Add to team'));
      await tester.pumpAndSettle();
      expect(find.textContaining('offline'), findsOneWidget);
      expect(find.text('Zoe'), findsWidgets);

      actions.failure = null;
      await tester.tap(find.text('Add to team'));
      await tester.pumpAndSettle();
      expect(actions.saved, hasLength(1));
    });
  });

  group('Editing a professional', () {
    testWidgets('switching to own hours starts from the salon week', (tester) async {
      final actions = _FakeTeamActions();
      await _pump(tester, location: '/schedule/team/pro-olive', actions: actions);

      await _scrollTo(tester, find.text('Their own hours'));
      await tester.tap(find.text('Their own hours'));
      await tester.pumpAndSettle();
      expect(find.text("Olive's hours"), findsOneWidget);

      // Friday off; Saturday on, when the salon is closed.
      Finder daySwitch(String day) => find.descendant(
            of: find.ancestor(of: find.text(day), matching: find.byType(Row)).first,
            matching: find.byType(Switch),
          );
      await _scrollTo(tester, find.text('Friday'));
      await tester.tap(daySwitch('Friday'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Saturday'));
      await tester.tap(daySwitch('Saturday'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The salon is closed on Saturdays'), findsOneWidget);
      await tester.tap(daySwitch('Saturday'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      final hours = actions.saved.single.hours!;
      expect([for (var day = 1; day <= 7; day++) if (hours.isOpenOn(day)) day], [1, 2, 3, 4]);
    });

    testWidgets('someone with bookings to do is not removed', (tester) async {
      final actions = _FakeTeamActions()
        ..failure = const BookingFailure(BookingFailureCode.professionalHasBookings, details: {'count': 2});
      await _pump(tester, location: '/schedule/team/pro-mia', actions: actions);
      await _scrollTo(tester, find.text('Remove from team'));
      await tester.tap(find.text('Remove from team'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 bookings to do'), findsOneWidget);
      expect(actions.removed, isEmpty);
    });

    testWidgets('the only person cannot be removed', (tester) async {
      await _pump(tester, location: '/schedule/team/pro-olive', team: const [olive]);
      await _scrollTo(tester, find.text('Takes bookings'));
      expect(find.text('Remove from team'), findsNothing);
    });

    testWidgets('someone who has left', (tester) async {
      await _pump(tester, location: '/schedule/team/gone');
      expect(find.text('Not on your team'), findsOneWidget);
    });
  });

  group('Time off', () {
    final tomorrow = DateTime.now().toUtc().add(const Duration(days: 1));
    TimeOffBlock block(String id, String? professionalId) => TimeOffBlock(
          id: id,
          startsAt: tomorrow,
          endsAt: tomorrow.add(const Duration(hours: 2)),
          professionalId: professionalId,
        );

    testWidgets('says whose it is', (tester) async {
      await _pump(tester, location: '/schedule/time-off', timeOff: [block('a', null), block('b', 'pro-mia')]);
      expect(find.text('Whole salon'), findsOneWidget);
      expect(find.text('Mia Moss'), findsOneWidget);
    });

    testWidgets('for one professional: only what affects them, and new time off is theirs', (tester) async {
      final schedule = _FakeSchedule();
      final bookings = _NoClashes();
      await _pump(
        tester,
        location: '/schedule/time-off?professional=pro-mia',
        timeOff: [block('a', null), block('b', 'pro-olive')],
        schedule: schedule,
        bookings: bookings,
      );
      expect(find.text("Mia's time off"), findsOneWidget);
      expect(find.text('Whole salon'), findsOneWidget);
      expect(find.text('Olive Owens'), findsNothing);

      await tester.tap(find.text('Add time off'));
      await tester.pumpAndSettle();
      expect(find.text('Mia Moss'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add time off').last);
      await tester.pumpAndSettle();
      expect(schedule.timeOff, ['pro-mia']);
      // Only her appointments can clash with it.
      expect(bookings.asked, ['pro-mia']);
    });

    testWidgets('works as before for someone on their own', (tester) async {
      final schedule = _FakeSchedule();
      await _pump(
        tester,
        location: '/schedule/time-off',
        team: const [olive],
        timeOff: [block('a', null)],
        schedule: schedule,
      );
      expect(find.text('Whole salon'), findsNothing);
      await tester.tap(find.text('Add time off'));
      await tester.pumpAndSettle();
      expect(find.text('Whole salon'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Add time off').last);
      await tester.pumpAndSettle();
      expect(schedule.timeOff, [null]);
    });
  });
}
