import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myglo/src/core/routing/app_router.dart';
import 'package:myglo/src/core/theme/app_theme.dart';
import 'package:myglo/src/core/utils/formatters.dart';
import 'package:myglo/src/features/customers/booking/controllers/availability_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/booking_draft_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/checkout_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/service_selection_controller.dart';
import 'package:myglo/src/features/customers/booking/views/select_date_time_screen.dart';
import 'package:myglo/src/features/customers/booking/views/widgets/professional_picker.dart';
import 'package:myglo/src/features/customers/provider_profile/controllers/public_provider_profile_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/controllers/provider_services_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/models/service_model.dart';
import 'package:myglo/src/features/shared/authentication/models/profile_model.dart';
import 'package:myglo/src/features/shared/authentication/models/user_role.dart';
import 'package:myglo/src/features/shared/bookings/controllers/booking_controllers.dart';
import 'package:myglo/src/features/shared/bookings/models/available_slot.dart';
import 'package:myglo/src/features/shared/bookings/models/booking.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_enums.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_failure.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_repository.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_settings.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_time.dart';
import 'package:myglo/src/features/shared/bookings/models/working_hours.dart';
import 'package:myglo/src/features/shared/professionals/controllers/professionals_controllers.dart';
import 'package:myglo/src/features/shared/professionals/models/professional.dart';

import 'support/booking_fixtures.dart';
import 'support/professional_fixtures.dart';

const _providerId = 'prov-1';
const _nextStep = 'Location step';

/// Tomorrow on the Gold Coast at [hour]:[minute].
AvailableSlot _tomorrowAt(int hour, [int minute = 0]) {
  final day = BookingTime.todayIn(BookingTime.defaultTimeZone).add(const Duration(days: 1));
  final local = DateTime.utc(day.year, day.month, day.day, hour, minute);
  return AvailableSlot(startsAt: BookingTime.instantOf(local, BookingTime.defaultTimeZone), local: local);
}

/// Stands in for the server: whatever is in [slots] when asked, or in
/// [byProfessional] when one is asked for.
class _Availability {
  List<AvailableSlot> slots = [_tomorrowAt(9), _tomorrowAt(9, 30), _tomorrowAt(14)];
  Map<String, List<AvailableSlot>> byProfessional = {};
  final requests = <SlotRequest>[];

  SlotCalendar serve(SlotRequest request) {
    requests.add(request);
    return SlotCalendar(
      (byProfessional[request.professionalId] ?? slots)
          .where((slot) => !slot.day.isBefore(request.from) && !slot.day.isAfter(request.to)),
    );
  }
}

/// Answers `create_booking` only when the test says so.
class _SlowBookingRepository implements BookingRepository {
  final reply = Completer<Booking>();
  String? bookingId;

  @override
  Future<Booking> createBooking(BookingRequest request) {
    bookingId = request.bookingId;
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _Availability availability, {
  BookingRepository? bookings,
  List<Professional> team = const [olive],
}) async {
  // A phone screen (390 × 844), so the times sit where they would on a device.
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: '/time',
    routes: [
      GoRoute(
        path: '/time',
        builder: (_, _) => const SelectDateTimeScreen(providerId: _providerId),
      ),
      GoRoute(
        path: '/provider/:id/book/time/location',
        name: AppRoute.bookingLocation.name,
        builder: (_, _) => const Scaffold(body: Text(_nextStep)),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        publicProviderProfileProvider(_providerId).overrideWith(
          (ref) => const ProfileModel(id: _providerId, role: UserRole.provider, providerName: 'Glow Studio'),
        ),
        providerServicesProvider(_providerId).overrideWith(
          (ref) => [
            ServiceModel(
              id: 'svc-1',
              providerId: _providerId,
              name: 'Lash lift',
              description: '',
              price: 85,
              durationMinutes: 70,
              createdAt: DateTime.utc(2026, 9, 1),
            ),
          ],
        ),
        bookingSettingsProvider(_providerId).overrideWith(
          (ref) => Stream.value(const ProviderBookingSettings(providerId: _providerId)),
        ),
        workingHoursProvider(_providerId).overrideWith(
          (ref) async => WeeklySchedule([
            for (var day = 1; day <= 7; day++)
              WorkingHoursRange(weekday: day, opensMinutes: 9 * 60, closesMinutes: 17 * 60),
          ]),
        ),
        teamProvider(_providerId).overrideWith((ref) async => team),
        availableSlotsProvider.overrideWith((ref, request) async => availability.serve(request)),
        if (bookings != null) bookingRepositoryProvider.overrideWithValue(bookings),
      ],
      child: MaterialApp.router(
        theme: AppTheme.lightTheme,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  final container = ProviderScope.containerOf(tester.element(find.byType(SelectDateTimeScreen)));
  container.read(selectedServiceIdsProvider(_providerId).notifier).select('svc-1');
  await tester.pumpAndSettle();
  return container;
}

/// Scrolls the page (not the row of faces) until [finder] can be tapped.
Future<void> _scrollTo(WidgetTester tester, Finder finder, {double delta = 200}) async {
  await tester.scrollUntilVisible(finder, delta, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the first day with times, grouped by part of the day', (tester) async {
    await _pump(tester, _Availability());

    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('Afternoon'), findsOneWidget);
    expect(find.text('9:00 am'), findsOneWidget);
    expect(find.text('9:30 am'), findsOneWidget);
    expect(find.text('2:00 pm'), findsOneWidget);
    expect(find.text('Pick a time'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue')).onPressed, isNull);
  });

  testWidgets('picking a time shows the appointment and continues to the location', (tester) async {
    final container = await _pump(tester, _Availability());

    await tester.tap(find.text('9:30 am'));
    await tester.pumpAndSettle();

    expect(find.text('9:30 am – 10:40 am'), findsOneWidget);
    expect(container.read(bookingDraftProvider(_providerId)).slot, _tomorrowAt(9, 30));

    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
    expect(find.text(_nextStep), findsOneWidget);
  });

  testWidgets('a chosen time that is taken meanwhile is cleared with a warning', (tester) async {
    final availability = _Availability();
    final container = await _pump(tester, availability);
    await tester.tap(find.text('9:30 am'));
    await tester.pumpAndSettle();

    // Someone else books 9:30 and the live signal makes the screen refetch.
    availability.slots = [_tomorrowAt(9), _tomorrowAt(14)];
    container.invalidate(availableSlotsProvider);
    await tester.pumpAndSettle();

    expect(container.read(bookingDraftProvider(_providerId)).slot, isNull);
    expect(find.text(slotTakenMessage), findsOneWidget);
    expect(find.text('9:30 am'), findsNothing);
    expect(find.text('Pick a time'), findsOneWidget);
  });

  group('choosing who it is with', () {
    testWidgets("a provider who works alone doesn't ask", (tester) async {
      final availability = _Availability();
      await _pump(tester, availability);
      expect(find.text('Who with?'), findsNothing);
      expect(find.byType(ProfessionalPicker), findsNothing);
      expect(availability.requests.last.professionalId, isNull);
    });

    testWidgets('shows their own times and asks for a time again', (tester) async {
      final availability = _Availability()..byProfessional = {'pro-mia': [_tomorrowAt(14)]};
      final container = await _pump(tester, availability, team: [olive, mia]);
      expect(find.text('Who with?'), findsOneWidget);
      expect(find.text('Anyone'), findsOneWidget);

      await _scrollTo(tester, find.text('9:30 am'));
      await tester.tap(find.text('9:30 am'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Mia Moss'), delta: -200);
      await tester.tap(find.text('Mia Moss'));
      await tester.pumpAndSettle();

      final draft = container.read(bookingDraftProvider(_providerId));
      expect(draft.professionalId, 'pro-mia');
      expect(draft.slot, isNull);
      expect(availability.requests.last.professionalId, 'pro-mia');
      await _scrollTo(tester, find.text('2:00 pm'));
      expect(find.text('9:30 am'), findsNothing);
      // Her not being free at 9:30 isn't someone else taking it.
      expect(find.text(slotTakenMessage), findsNothing);

      await tester.tap(find.text('2:00 pm'));
      await tester.pumpAndSettle();
      expect(find.textContaining(' · Mia'), findsOneWidget);
    });

    testWidgets('tapping a day brings its times into view', (tester) async {
      await _pump(tester, _Availability(), team: [olive, mia]);
      final screen = tester.getSize(find.byType(SelectDateTimeScreen)).height;
      final today = BookingTime.todayIn(BookingTime.defaultTimeZone);
      final tomorrow = today.add(const Duration(days: 1));
      // The calendar opens on the month of the first free time.
      await tester.tap(find.text('${tomorrow.day}').first);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text(Formatters.dateLong(tomorrow))).dy, lessThan(screen * 0.6));
    });

    testWidgets('only those who do the services are offered', (tester) async {
      const nails = Professional(
        id: 'pro-nel',
        providerId: _providerId,
        name: 'Nel Nailer',
        allServices: false,
        serviceIds: {'svc-other'},
      );
      await _pump(tester, _Availability(), team: [olive, mia, nails, pausedZoe]);
      expect(find.text('Olive Owens'), findsOneWidget);
      expect(find.text('Nel Nailer'), findsNothing);
      expect(find.text('Zoe'), findsNothing);
    });

    testWidgets('one person who does them is named instead of a choice', (tester) async {
      const nails = Professional(id: 'pro-nel', providerId: _providerId, name: 'Nel', allServices: false);
      final availability = _Availability();
      await _pump(tester, availability, team: [mia, nails]);
      expect(find.text('With Mia Moss'), findsOneWidget);
      expect(find.text('Who with?'), findsNothing);
      expect(availability.requests.last.professionalId, isNull);
    });

    testWidgets('nobody who does them: says so instead of an empty calendar', (tester) async {
      const nails = Professional(id: 'pro-nel', providerId: _providerId, name: 'Nel', allServices: false);
      const hair = Professional(id: 'pro-hal', providerId: _providerId, name: 'Hal', allServices: false);
      await _pump(tester, _Availability(), team: const [nails, hair]);
      expect(find.text('Nobody is taking bookings for this'), findsOneWidget);
      expect(find.text('Change services'), findsOneWidget);
    });

    testWidgets('someone who is booked out can be swapped for anyone', (tester) async {
      final availability = _Availability()..byProfessional = {'pro-mia': []};
      final container = await _pump(tester, availability, team: [olive, mia]);
      await tester.tap(find.text('Mia Moss'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('See anyone who is free'));
      expect(find.textContaining('Mia has no free times in'), findsOneWidget);
      await tester.tap(find.text('See anyone who is free'));
      await tester.pumpAndSettle();
      expect(container.read(bookingDraftProvider(_providerId)).professionalId, isNull);
      await _scrollTo(tester, find.text('9:30 am'));
    });

    testWidgets('someone who stops taking bookings is dropped with a notice', (tester) async {
      final container = await _pump(tester, _Availability(), team: [olive, pausedZoe]);
      container.read(bookingDraftProvider(_providerId).notifier).selectProfessional('pro-zoe');
      await tester.pumpAndSettle();
      expect(container.read(bookingDraftProvider(_providerId)).professionalId, isNull);
      expect(find.textContaining("can't do this booking"), findsOneWidget);
    });
  });

  group("the client's own booking taking the time", () {
    // The payment step sits on top of this screen, which stays alive and sees
    // the provider's times change when the booking is made.
    Future<(ProviderContainer, Future<Booking?>)> sendRequest(
      WidgetTester tester,
      _Availability availability,
      _SlowBookingRepository bookings,
    ) async {
      final container = await _pump(tester, availability, bookings: bookings);
      await tester.tap(find.text('9:30 am'));
      await tester.pumpAndSettle();
      final checkout = container.listen(checkoutControllerProvider(_providerId), (_, _) {});
      addTearDown(checkout.close);
      container.read(bookingDraftProvider(_providerId).notifier).selectLocation(BookingLocationType.studio);
      final result = container.read(checkoutControllerProvider(_providerId).notifier).submit(
            selection: container.read(serviceSelectionProvider(_providerId)),
            draft: container.read(bookingDraftProvider(_providerId)),
            phone: '0412345678',
          );
      // The server booked 9:30 and the live signal arrives before its reply.
      availability.slots = [_tomorrowAt(9), _tomorrowAt(14)];
      container.invalidate(availableSlotsProvider);
      await tester.pumpAndSettle();
      return (container, result);
    }

    testWidgets("isn't reported as someone else having taken it", (tester) async {
      final bookings = _SlowBookingRepository();
      final (container, result) = await sendRequest(tester, _Availability(), bookings);
      final draft = container.read(bookingDraftProvider(_providerId));
      expect(draft.slot, _tomorrowAt(9, 30));
      expect(draft.attemptId, bookings.bookingId);
      expect(find.text(slotTakenMessage), findsNothing);

      // Nor once it's booked, while the confirmation is opening.
      bookings.reply.complete(sampleBooking(id: bookings.bookingId!, status: BookingStatus.pending));
      expect((await result)?.id, bookings.bookingId);
      container.invalidate(availableSlotsProvider);
      await tester.pumpAndSettle();
      expect(container.read(bookingDraftProvider(_providerId)).slot, _tomorrowAt(9, 30));
      expect(find.text(slotTakenMessage), findsNothing);
    });

    testWidgets('keeps the attempt when the reply never came back', (tester) async {
      final bookings = _SlowBookingRepository();
      final (container, result) = await sendRequest(tester, _Availability(), bookings);
      bookings.reply.completeError(const SocketException('Connection reset'));
      expect(await result, isNull);
      container.read(checkoutControllerProvider(_providerId).notifier).reset();

      container.invalidate(availableSlotsProvider);
      await tester.pumpAndSettle();
      // Sending it again returns the same booking rather than making another.
      expect(container.read(bookingDraftProvider(_providerId)).attemptId, bookings.bookingId);
      expect(find.text(slotTakenMessage), findsNothing);
    });

    testWidgets('still warns once the server has refused the booking', (tester) async {
      final availability = _Availability();
      final bookings = _SlowBookingRepository();
      final (container, result) = await sendRequest(tester, availability, bookings);
      bookings.reply.completeError(const BookingFailure(BookingFailureCode.phoneInvalid));
      expect(await result, isNull);
      container.read(checkoutControllerProvider(_providerId).notifier).reset();

      container.invalidate(availableSlotsProvider);
      await tester.pumpAndSettle();
      expect(container.read(bookingDraftProvider(_providerId)).slot, isNull);
      expect(find.text(slotTakenMessage), findsOneWidget);
    });
  });
}
