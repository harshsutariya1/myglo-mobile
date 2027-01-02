import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myglo/src/core/location/address_geocoder.dart';
import 'package:myglo/src/core/location/geo_point.dart';
import 'package:myglo/src/core/config/remote_app_config.dart';
import 'package:myglo/src/core/routing/app_router.dart';
import 'package:myglo/src/core/theme/app_theme.dart';
import 'package:myglo/src/features/customers/booking/controllers/availability_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/booking_draft_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/booking_location_controller.dart';
import 'package:myglo/src/features/customers/booking/controllers/service_selection_controller.dart';
import 'package:myglo/src/features/customers/booking/views/booking_flow_navigation.dart';
import 'package:myglo/src/features/customers/booking/views/booking_payment_screen.dart';
import 'package:myglo/src/features/customers/booking/views/booking_review_screen.dart';
import 'package:myglo/src/features/customers/booking/views/select_date_time_screen.dart';
import 'package:myglo/src/features/customers/booking/views/select_professional_screen.dart';
import 'package:myglo/src/features/customers/booking/views/select_services_screen.dart';
import 'package:myglo/src/features/customers/booking/views/widgets/professional_option_tile.dart';
import 'package:myglo/src/features/customers/provider_profile/controllers/public_provider_profile_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/controllers/provider_services_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/models/service_model.dart';
import 'package:myglo/src/features/shared/authentication/controllers/user_profile_provider.dart';
import 'package:myglo/src/features/shared/authentication/models/profile_model.dart';
import 'package:myglo/src/features/shared/authentication/models/user_role.dart';
import 'package:myglo/src/features/shared/bookings/controllers/booking_controllers.dart';
import 'package:myglo/src/features/shared/bookings/models/availability_repository.dart';
import 'package:myglo/src/features/shared/bookings/models/available_slot.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_enums.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_settings.dart';
import 'package:myglo/src/features/shared/bookings/models/booking_time.dart';
import 'package:myglo/src/features/shared/bookings/models/client_address.dart';
import 'package:myglo/src/features/shared/bookings/models/working_hours.dart';
import 'package:myglo/src/features/shared/professionals/controllers/professionals_controllers.dart';
import 'package:myglo/src/features/shared/professionals/models/professional.dart';

import 'support/professional_fixtures.dart';

const _id = 'prov-1';
const _paymentStep = 'Payment step';
const _home = ClientAddress(
  line1: '12 Smith Street',
  suburb: 'Southport',
  state: AustralianState.qld,
  postcode: '4215',
);

AvailableSlot _slotAt(int hour) {
  final day = BookingTime.todayIn(BookingTime.defaultTimeZone).add(const Duration(days: 1));
  final local = DateTime.utc(day.year, day.month, day.day, hour);
  return AvailableSlot(startsAt: BookingTime.instantOf(local, BookingTime.defaultTimeZone), local: local);
}

ServiceModel _service(String id, String name) => ServiceModel(
      id: id,
      providerId: _id,
      name: name,
      description: '',
      price: 50,
      durationMinutes: 60,
      createdAt: DateTime.utc(2026, 9, 1),
    );

class _Geocoder implements AddressGeocoder {
  GeoPoint? point = const GeoPoint(latitude: -27.97, longitude: 153.4);
  int lookups = 0;
  Completer<void>? wait;

  @override
  Future<GeoPoint?> locate(String address) async {
    lookups++;
    await wait?.future;
    return point;
  }
}

class _Area implements AvailabilityRepository {
  bool within = true;

  @override
  Future<ServiceAreaCheck> checkServiceArea({required String providerId, required GeoPoint point}) async =>
      ServiceAreaCheck(withinArea: within, distanceKm: within ? 4 : 42, radiusKm: 20);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The booking flow in the app's own route layout, up to payment.
class _Flow {
  _Flow(this.tester);

  final WidgetTester tester;
  final geocoder = _Geocoder();
  final area = _Area();
  FutureOr<List<Professional>> Function() team = () => const [olive];
  ProviderBookingSettings settings = const ProviderBookingSettings(providerId: _id);
  String? studioAddress = '1 Cavill Ave, Surfers Paradise QLD 4217';
  String? phone = '0412345678';

  /// Opens the actual payment step rather than a stand-in.
  bool realPayment = false;
  late ProviderContainer container;

  BookingDraftController get draft => container.read(bookingDraftProvider(_id).notifier);

  Future<void> open() async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/provider/$_id/book',
      routes: [
        GoRoute(
          path: '/provider/:id/book',
          name: AppRoute.selectServices.name,
          builder: (_, _) => const SelectServicesScreen(providerId: _id),
          routes: [
            GoRoute(
              path: AppRoute.selectProfessional.path,
              name: AppRoute.selectProfessional.name,
              builder: (_, _) => const SelectProfessionalScreen(providerId: _id),
            ),
            GoRoute(
              path: AppRoute.selectDateTime.path,
              name: AppRoute.selectDateTime.name,
              builder: (_, _) => const SelectDateTimeScreen(providerId: _id),
              routes: [
                GoRoute(
                  path: AppRoute.bookingReview.path,
                  name: AppRoute.bookingReview.name,
                  builder: (_, _) => const BookingReviewScreen(providerId: _id),
                  routes: [
                    GoRoute(
                      path: AppRoute.bookingPayment.path,
                      name: AppRoute.bookingPayment.name,
                      builder: (_, _) => realPayment
                          ? const BookingPaymentScreen(providerId: _id)
                          : Scaffold(appBar: AppBar(), body: const Text(_paymentStep)),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          userProfileProvider.overrideWith((ref) async => null),
          remoteAppConfigProvider.overrideWith((ref) async => const RemoteAppConfig()),
          recentAddressesProvider.overrideWith((ref) async => const []),
          publicProviderProfileProvider(_id).overrideWith(
            (ref) => ProfileModel(
              id: _id,
              role: UserRole.provider,
              providerName: 'Glow Studio',
              addressText: studioAddress,
            ),
          ),
          providerServicesProvider(_id).overrideWith(
            (ref) => [_service('svc-1', 'Lash lift'), _service('svc-2', 'Lash tint')],
          ),
          bookingSettingsProvider(_id).overrideWith((ref) => Stream.value(settings)),
          workingHoursProvider(_id).overrideWith((ref) async => WeeklySchedule(const [])),
          teamProvider(_id).overrideWith((ref) => team()),
          availableSlotsProvider.overrideWith(
            (ref, request) async => SlotCalendar(
              [_slotAt(9), _slotAt(14)]
                  .where((slot) => !slot.day.isBefore(request.from) && !slot.day.isAfter(request.to)),
            ),
          ),
          addressGeocoderProvider.overrideWithValue(geocoder),
          availabilityRepositoryProvider.overrideWithValue(area),
        ],
        child: MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
      ),
    );
    await tester.pump();
    container = ProviderScope.containerOf(tester.element(find.byType(SelectServicesScreen)));
    container.read(selectedServiceIdsProvider(_id).notifier).select('svc-1');
    if (phone != null) draft.setPhone(phone!);
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> next() => tap(find.widgetWithText(FilledButton, 'Continue').hitTestable());
  Future<void> toPayment() => tap(find.widgetWithText(FilledButton, 'Continue to payment'));
  Future<void> back() => tap(find.byType(BackButton).hitTestable());

  /// From the services to the review, with a time picked.
  Future<void> toReview() async {
    await next();
    if (find.byType(SelectProfessionalScreen).evaluate().isNotEmpty) await next();
    await tap(find.text('9:00 am'));
    await next();
    expect(find.byType(BookingReviewScreen), findsOneWidget);
  }

  Future<void> enter(String label, String text) async {
    final field = find.widgetWithText(TextFormField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  Future<void> enterAddress() async {
    await enter('Street address', _home.line1);
    await enter('Suburb', _home.suburb);
    await enter('Postcode', _home.postcode);
  }

  bool isSelected(String name) =>
      tester.widget<ProfessionalOptionTile>(find.widgetWithText(ProfessionalOptionTile, name)).selected;
}

void main() {
  group('Professional step', () {
    testWidgets('comes between the services and the times for a team', (tester) async {
      final flow = _Flow(tester)..team = () => [olive, mia];
      await flow.open();
      expect(find.text('STEP 1 OF 5'), findsOneWidget);
      await flow.next();

      expect(find.text('Choose a professional'), findsOneWidget);
      expect(find.text('STEP 2 OF 5'), findsOneWidget);
      expect(flow.isSelected('Anyone'), isTrue);
      await flow.tap(find.text('Mia Moss'));
      expect(flow.isSelected('Mia Moss'), isTrue);
      expect(flow.isSelected('Anyone'), isFalse);
      await flow.next();

      expect(find.text('With Mia Moss'), findsOneWidget);
      expect(find.text('STEP 3 OF 5'), findsOneWidget);
      expect(flow.container.read(bookingDraftProvider(_id)).professionalId, 'pro-mia');
    });

    testWidgets('is skipped for a provider who works alone', (tester) async {
      final flow = _Flow(tester);
      await flow.open();
      expect(find.text('STEP 1 OF 4'), findsOneWidget);
      await flow.next();
      expect(find.byType(SelectDateTimeScreen), findsOneWidget);
      expect(find.text('STEP 2 OF 4'), findsOneWidget);
    });

    testWidgets('moves on by itself when the team turns out to be one person', (tester) async {
      final loading = Completer<List<Professional>>();
      final flow = _Flow(tester)..team = () => loading.future;
      await flow.open();
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SelectProfessionalScreen), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue').last).onPressed, isNull);

      loading.complete(const [olive]);
      await tester.pumpAndSettle();
      expect(find.byType(SelectDateTimeScreen), findsOneWidget);
      await flow.back();
      // Back to the services, not to an empty step.
      expect(find.byType(SelectServicesScreen), findsOneWidget);
      expect(find.byType(SelectProfessionalScreen), findsNothing);
    });

    testWidgets("lists those who don't do the services with the reason, unselectable", (tester) async {
      const nel = Professional(
        id: 'pro-nel',
        providerId: _id,
        name: 'Nel Nailer',
        allServices: false,
        serviceIds: {'svc-2'},
      );
      final flow = _Flow(tester)..team = () => [nel, olive, mia, pausedZoe];
      await flow.open();
      await flow.next();
      expect(find.text("Doesn't do Lash lift"), findsOneWidget);
      expect(find.text('Zoe'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Nel Nailer')).dy,
        greaterThan(tester.getTopLeft(find.text('Mia Moss')).dy),
      );
      await flow.tap(find.text('Nel Nailer'));
      expect(flow.container.read(bookingDraftProvider(_id)).professionalId, isNull);
    });

    testWidgets('the only one who does the services is already chosen', (tester) async {
      const nel = Professional(id: 'pro-nel', providerId: _id, name: 'Nel', allServices: false);
      final flow = _Flow(tester)..team = () => [mia, nel];
      await flow.open();
      await flow.next();
      expect(find.text('Anyone'), findsNothing);
      expect(flow.isSelected('Mia Moss'), isTrue);
      await flow.next();
      expect(find.text('With Mia Moss'), findsOneWidget);
    });

    testWidgets('services nobody does together are explained', (tester) async {
      const nel = Professional(id: 'pro-nel', providerId: _id, name: 'Nel', allServices: false, serviceIds: {'svc-2'});
      final flow = _Flow(tester)..team = () => [mia, nel];
      await flow.open();
      flow.container.read(selectedServiceIdsProvider(_id).notifier).select('svc-2');
      await tester.pumpAndSettle();
      await flow.next();
      expect(find.text('Nobody does all of these together'), findsOneWidget);
      await flow.tap(find.text('Change services'));
      expect(find.byType(SelectServicesScreen), findsOneWidget);
    });

    testWidgets("a team that doesn't load can be retried or booked as anyone", (tester) async {
      var fails = true;
      final flow = _Flow(tester)..team = () => fails ? throw Exception('offline') : [olive, mia];
      await flow.open();
      await flow.next();
      expect(find.text("The team didn't load"), findsOneWidget);
      await flow.next();
      expect(find.byType(SelectDateTimeScreen), findsOneWidget);
      await flow.back();

      fails = false;
      await flow.tap(find.text('Try again'));
      expect(find.text('Mia Moss'), findsOneWidget);
    });

    testWidgets('someone who stops taking bookings is dropped with a notice', (tester) async {
      var people = [olive, mia, const Professional(id: 'pro-kit', providerId: _id, name: 'Kit')];
      final flow = _Flow(tester)..team = () => people;
      await flow.open();
      await flow.next();
      await flow.tap(find.text('Mia Moss'));
      people = [people.first, people.last];
      flow.container.invalidate(teamProvider(_id));
      await tester.pumpAndSettle();
      expect(flow.container.read(bookingDraftProvider(_id)).professionalId, isNull);
      expect(flow.isSelected('Anyone'), isTrue);
      expect(find.textContaining("can't do this booking"), findsOneWidget);
    });

    testWidgets('a paused provider says so', (tester) async {
      final flow = _Flow(tester)
        ..team = (() => [olive, mia])
        ..settings = const ProviderBookingSettings(providerId: _id, acceptsBookings: false);
      await flow.open();
      await flow.next();
      expect(find.text('Not taking bookings right now'), findsOneWidget);
    });

    testWidgets('can be changed from the review, which asks for a time again', (tester) async {
      final flow = _Flow(tester)..team = () => [olive, mia];
      await flow.open();
      await flow.toReview();
      expect(find.text('Anyone who is free'), findsOneWidget);
      await flow.tap(find.text('Change').last);
      expect(find.byType(SelectProfessionalScreen), findsOneWidget);
      expect(find.byType(BookingReviewScreen), findsNothing);
      await flow.tap(find.text('Mia Moss'));
      await flow.next();
      expect(find.text('Pick a time'), findsOneWidget);
      await flow.tap(find.text('2:00 pm'));
      await flow.next();
      expect(find.text('Mia Moss'), findsOneWidget);
    });

    testWidgets('opens after the services when it was skipped on the way', (tester) async {
      var people = [olive];
      final flow = _Flow(tester)..team = () => people;
      await flow.open();
      await flow.toReview();
      // The provider takes someone on meanwhile.
      people = [olive, mia];
      flow.container.invalidate(teamProvider(_id));
      await tester.pumpAndSettle();
      returnToProfessionalStep(tester.element(find.byType(BookingReviewScreen)), _id);
      await tester.pumpAndSettle();
      expect(find.text('Mia Moss'), findsOneWidget);
      expect(find.byType(BookingReviewScreen), findsNothing);
      await flow.back();
      expect(find.text('Select services'), findsOneWidget);
      expect(find.byType(SelectDateTimeScreen), findsNothing);
    });
  });

  testWidgets('the price is on the payment step, whose Edit goes back to the services', (tester) async {
    final flow = _Flow(tester)..realPayment = true;
    await flow.open();
    await flow.toReview();
    // The review still says what is booked.
    expect(find.text('Lash lift'), findsOneWidget);
    expect(find.text('Booking fee', skipOffstage: false), findsNothing);
    expect(find.text('Edit services', skipOffstage: false), findsNothing);

    await flow.toPayment();
    expect(find.text('Booking fee'), findsOneWidget);
    await flow.tap(find.text('Edit services'));
    expect(find.text('Select services'), findsOneWidget);
    expect(find.byType(BookingPaymentScreen), findsNothing);
    expect(flow.container.read(selectedServiceIdsProvider(_id)), ['svc-1']);
  });

  group('Location on the review', () {
    const both = ProviderBookingSettings(providerId: _id, offersMobile: true, travelRadiusKm: 20);
    const homeOnly = ProviderBookingSettings(providerId: _id, offersStudio: false, offersMobile: true);

    testWidgets('a studio-only provider shows the address, with nothing to choose', (tester) async {
      final flow = _Flow(tester);
      await flow.open();
      await flow.toReview();
      expect(find.text('STEP 3 OF 4'), findsOneWidget);
      expect(find.text("At Glow Studio's studio"), findsOneWidget);
      expect(find.text('At your place'), findsNothing);
      await flow.toPayment();
      expect(find.text(_paymentStep), findsOneWidget);
      expect(flow.container.read(bookingDraftProvider(_id)).locationType, BookingLocationType.studio);
      expect(flow.geocoder.lookups, 0);
    });

    testWidgets('a home visit needs an address in range before paying', (tester) async {
      final flow = _Flow(tester)..settings = both;
      await flow.open();
      await flow.toReview();
      await flow.tap(find.text('At your place'));
      await flow.toPayment();
      expect(find.text(_paymentStep), findsNothing);
      expect(flow.geocoder.lookups, 0);

      await flow.enterAddress();
      flow.area.within = false;
      await flow.toPayment();
      expect(find.textContaining('outside the travel area'), findsOneWidget);
      expect(find.textContaining('Choose their studio or another address.'), findsOneWidget);
      expect(find.text(_paymentStep), findsNothing);

      flow.area.within = true;
      await flow.enter('Street address', '14 Smith Street');
      expect(find.textContaining('outside the travel area'), findsNothing);
      await flow.toPayment();
      expect(find.text(_paymentStep), findsOneWidget);
      final draft = flow.container.read(bookingDraftProvider(_id));
      expect(draft.locationType, BookingLocationType.client);
      expect(draft.hasLocation, isTrue);
      expect(draft.address!.line1, '14 Smith Street');
    });

    testWidgets('choosing home keeps its heading on screen as the map closes', (tester) async {
      final flow = _Flow(tester)..settings = both;
      await flow.open();
      await flow.toReview();
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('At your place'));
      await tester.pumpAndSettle();
      expect(find.text('At your place').hitTestable(), findsOneWidget);
      expect(find.text('LOCATION').hitTestable(), findsOneWidget);
    });

    testWidgets('going back and on again keeps the same booking attempt', (tester) async {
      final flow = _Flow(tester)..settings = homeOnly;
      await flow.open();
      await flow.toReview();
      await flow.enterAddress();
      await flow.toPayment();
      final attempt = flow.container.read(bookingDraftProvider(_id)).attemptId;
      await flow.back();
      await flow.toPayment();
      expect(find.text(_paymentStep), findsOneWidget);
      // A new one could book twice after a reply that never arrived.
      expect(flow.container.read(bookingDraftProvider(_id)).attemptId, attempt);
      expect(flow.geocoder.lookups, 1);
    });

    testWidgets('an address the server turned down is checked again', (tester) async {
      final flow = _Flow(tester)..settings = homeOnly;
      await flow.open();
      await flow.toReview();
      await flow.enterAddress();
      await flow.toPayment();
      await flow.back();
      flow.draft.requireAddressCheck();
      flow.area.within = false;
      await flow.toPayment();
      expect(flow.geocoder.lookups, 2);
      expect(find.textContaining('Choose another address.'), findsOneWidget);
      expect(find.textContaining('their studio'), findsNothing);
    });

    testWidgets('leaving while the address is checked stays where the client went', (tester) async {
      final flow = _Flow(tester)..settings = homeOnly;
      await flow.open();
      await flow.toReview();
      await flow.enterAddress();
      flow.geocoder.wait = Completer();
      await tester.tap(find.widgetWithText(FilledButton, 'Continue to payment'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byType(BackButton).hitTestable());
      await tester.pump();
      flow.geocoder.wait!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(SelectDateTimeScreen), findsOneWidget);
      expect(find.text(_paymentStep), findsNothing);
    });

    testWidgets('a missing phone number is brought into view', (tester) async {
      final flow = _Flow(tester)
        ..settings = both
        ..phone = null;
      await flow.open();
      await flow.toReview();
      await flow.toPayment();
      expect(find.text(_paymentStep), findsNothing);
      expect(find.text('Add a number the provider can reach you on').hitTestable(), findsOneWidget);
    });

    testWidgets('a provider with nowhere to go to cannot be booked', (tester) async {
      final flow = _Flow(tester)..studioAddress = null;
      await flow.open();
      await flow.toReview();
      expect(find.textContaining("hasn't said where they work yet"), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue to payment')).onPressed,
        isNull,
      );
    });
  });
}
