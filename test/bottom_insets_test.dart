import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myglo/src/core/routing/app_router.dart';
import 'package:myglo/src/core/theme/app_theme.dart';
import 'package:myglo/src/core/widgets/booking_button.dart';
import 'package:myglo/src/core/widgets/main_scaffold.dart';
import 'package:myglo/src/features/customers/booking/views/booking_flow_navigation.dart';
import 'package:myglo/src/features/customers/customer_profile/views/account_settings_screen.dart';
import 'package:myglo/src/features/discovery_feed/controllers/post_detail_controller.dart';
import 'package:myglo/src/features/discovery_feed/controllers/service_posts_controller.dart';
import 'package:myglo/src/features/discovery_feed/models/comments_repository.dart';
import 'package:myglo/src/features/discovery_feed/models/post_engagement.dart';
import 'package:myglo/src/features/discovery_feed/models/post_model.dart';
import 'package:myglo/src/features/discovery_feed/models/post_repository.dart';
import 'package:myglo/src/features/discovery_feed/views/post_detail_screen.dart';
import 'package:myglo/src/features/providers/provider_profiles/controllers/provider_services_controller.dart';
import 'package:myglo/src/features/providers/provider_profiles/models/service_model.dart';
import 'package:myglo/src/features/shared/authentication/controllers/user_profile_provider.dart';
import 'package:myglo/src/features/shared/authentication/models/profile_model.dart';
import 'package:myglo/src/features/shared/authentication/models/user_role.dart';
import 'package:myglo/src/features/shared/notifications/push/push_notifications_controller.dart';
import 'package:myglo/src/features/shared/reports/models/report.dart';
import 'package:myglo/src/features/shared/reports/views/report_sheet.dart';
import 'package:myglo/src/features/shared/reviews/controllers/reviews_controllers.dart';
import 'package:myglo/src/features/shared/reviews/models/review_summary.dart';
import 'package:myglo/src/features/shared/services/views/widgets/service_details_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

class _MockPosts extends Mock implements PostRepository {}

class _MockComments extends Mock implements CommentsRepository {}

class _NoPush extends PushNotificationsController {
  @override
  Future<PushStatus> build() async => PushStatus.off;
}

const _providerId = 'prov-1';
const _author = ProfileModel(id: _providerId, role: UserRole.provider, providerName: 'Glow Studio');

final _service = ServiceModel(
  id: 'svc-1',
  providerId: _providerId,
  name: 'Lash lift',
  description: 'Lift and tint.\n• Consultation\n• Lash lift\n• Tint\n• Aftercare kit',
  price: 85,
  durationMinutes: 60,
  createdAt: DateTime.utc(2026, 9, 1),
);

final _post = PostModel(
  id: 'post-1',
  authorId: _providerId,
  // No media keeps the test off the network image cache.
  mediaUrls: const [],
  caption: 'Fresh lift for summer',
  serviceId: 'svc-1',
  tagStatus: 'approved',
  likesCount: 12,
  commentsCount: 0,
  createdAt: DateTime.utc(2026, 9, 30),
  updatedAt: DateTime.utc(2026, 9, 30),
);

/// Phones that used to behave differently: how tall the screen is, and how
/// much of its bottom the system takes (none, gesture bar or home indicator,
/// three-button navigation).
const _phones = <({String name, Size size, double systemBar})>[
  (name: 'small phone, no system bar', size: Size(320, 568), systemBar: 0),
  (name: 'small Android, 3 buttons', size: Size(360, 640), systemBar: 48),
  (name: 'iPhone', size: Size(393, 852), systemBar: 34),
  (name: 'tall Android, gestures', size: Size(412, 915), systemBar: 24),
];

/// Runs [child] in the Discover tab, under the app's real tab bar.
Future<void> _pumpInTabs(
  WidgetTester tester, {
  required ({String name, Size size, double systemBar}) phone,
  required UserRole role,
  required Widget child,
  List<RouteBase> routes = const [],
}) async {
  tester.view
    ..physicalSize = phone.size
    ..devicePixelRatio = 1
    ..padding = FakeViewPadding(top: 24, bottom: phone.systemBar)
    ..viewPadding = FakeViewPadding(top: 24, bottom: phone.systemBar);
  addTearDown(tester.view.reset);

  final posts = _MockPosts();
  when(() => posts.getEngagement(any())).thenAnswer(
    (_) async => PostEngagement(likesCount: 12, commentsCount: 0, liked: false, updatedAt: DateTime.now()),
  );

  final router = GoRouter(
    initialLocation: AppRoute.discover.path,
    routes: [
      ShellRoute(
        builder: (_, _, child) => MainScaffold(child: child),
        routes: [
          GoRoute(path: AppRoute.discover.path, builder: (_, _) => child),
          GoRoute(
            path: AppRoute.bookings.path,
            name: AppRoute.bookings.name,
            builder: (_, _) => const Scaffold(body: Center(child: Text('My bookings'))),
          ),
        ],
      ),
      ...routes,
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
              id: 'viewer',
              appMetadata: const {},
              userMetadata: const {},
              aud: 'authenticated',
              createdAt: DateTime.utc(2026).toIso8601String(),
            ),
            role: role,
            profile: ProfileModel(id: 'viewer', role: role, firstName: 'Sam'),
          ),
        ),
        postRepositoryProvider.overrideWithValue(posts),
        commentsRepositoryProvider.overrideWithValue(_MockComments()),
        postProfileProvider(_providerId).overrideWith((ref) async => _author),
        serviceByIdProvider('svc-1').overrideWith((ref) async => _service),
        servicePostsProvider.overrideWith((ref, serviceId) => const []),
        providerReviewSummaryProvider(_providerId).overrideWith((ref) async => ReviewSummary.empty),
        serviceReviewSummaryProvider.overrideWith((ref, serviceId) async => ReviewSummary.empty),
        pushNotificationsProvider.overrideWith(_NoPush.new),
      ],
      child: MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the page holding [target] as far as it goes.
Future<void> _scrollToEnd(WidgetTester tester, Finder target) async {
  final position = Scrollable.of(tester.element(target)).position;
  position.jumpTo(position.maxScrollExtent);
  await tester.pumpAndSettle();
}

double _tabBarTop(WidgetTester tester) =>
    tester.getRect(find.ancestor(of: find.byType(NavigationBar), matching: find.byType(SafeArea)).first).top;

Widget _opener(Future<void> Function(BuildContext) open) => Scaffold(
      body: Builder(
        builder: (context) => Center(child: TextButton(onPressed: () => open(context), child: const Text('open'))),
      ),
    );

void main() {
  for (final phone in _phones) {
    group(phone.name, () {
      testWidgets('a post’s tagged service scrolls clear of the tab bar', (tester) async {
        // Providers have no booking bar, so the tab bar covers the post itself.
        await _pumpInTabs(tester, phone: phone, role: UserRole.provider, child: PostDetailScreen(post: _post));
        final service = find.text('TAGGED SERVICE', skipOffstage: false);
        await _scrollToEnd(tester, service);

        final card = tester.getRect(find.ancestor(of: service, matching: find.byType(InkWell)).first);
        expect(card.bottom, lessThanOrEqualTo(_tabBarTop(tester)));

        await tester.tap(service);
        await tester.pumpAndSettle();
        expect(find.text("What's included"), findsOneWidget);
      });

      testWidgets('for a client, the booking bar sits between the post and the tab bar', (tester) async {
        await _pumpInTabs(tester, phone: phone, role: UserRole.customer, child: PostDetailScreen(post: _post));
        final service = find.text('TAGGED SERVICE', skipOffstage: false);
        await _scrollToEnd(tester, service);

        final card = tester.getRect(find.ancestor(of: service, matching: find.byType(InkWell)).first);
        final button = tester.getRect(find.byType(BookingButton));
        expect(card.bottom, lessThanOrEqualTo(button.top));
        expect(button.bottom, lessThanOrEqualTo(_tabBarTop(tester)));
        // No blank band left where the tab bar's height was counted twice.
        expect(button.top - card.bottom, lessThan(60));
        expect(tester.takeException(), isNull);
      });

      testWidgets('service details open over the tab bar and scroll to the end', (tester) async {
        await _pumpInTabs(
          tester,
          phone: phone,
          role: UserRole.provider,
          child: _opener((context) => showServiceDetailsSheet(context, service: _service)),
        );
        expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        // The sheet covers the tab bar, rather than sliding up behind it.
        expect(find.byType(NavigationBar).hitTestable(), findsNothing);

        final last = find.text('Lift and tint.', skipOffstage: false);
        await tester.dragFrom(tester.getCenter(find.text('Lash lift').first), const Offset(0, -500));
        await tester.pumpAndSettle();
        await _scrollToEnd(tester, last);
        expect(tester.getRect(last).bottom, lessThanOrEqualTo(phone.size.height - phone.systemBar));
        // Nothing (such as the tab bar) is painted over it.
        expect(last.hitTestable(), findsOneWidget);
      });

      testWidgets('the Book now button is above the system bar and works', (tester) async {
        var booked = false;
        await _pumpInTabs(
          tester,
          phone: phone,
          role: UserRole.customer,
          child: _opener(
            (context) => showServiceDetailsSheet(context, service: _service, onBook: () => booked = true),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        final button = tester.getRect(find.byType(BookingButton));
        expect(button.bottom, lessThanOrEqualTo(phone.size.height - phone.systemBar));
        await tester.tap(find.text('Book now'));
        await tester.pumpAndSettle();
        expect(booked, isTrue);
      });

      testWidgets('account settings scroll clear of the tab bar', (tester) async {
        await _pumpInTabs(tester, phone: phone, role: UserRole.customer, child: const AccountSettingsScreen());
        final last = find.text('Delete Account', skipOffstage: false);
        await _scrollToEnd(tester, last);
        expect(tester.getRect(last).bottom, lessThanOrEqualTo(_tabBarTop(tester)));
      });

      testWidgets('a form sheet’s buttons clear the system bar', (tester) async {
        await _pumpInTabs(
          tester,
          phone: phone,
          role: UserRole.customer,
          child: _opener((context) => showReportSheet(context, target: ReportTarget.post, targetId: 'post-1')),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final cancel = find.text('Cancel', skipOffstage: false);
        await _scrollToEnd(tester, cancel);
        final button = tester.getRect(find.ancestor(of: cancel, matching: find.byType(TextButton)));
        expect(button.bottom, lessThanOrEqualTo(phone.size.height - phone.systemBar));
      });
    });
  }

  testWidgets('leaving the booking flow for Bookings closes sheets left over the tabs', (tester) async {
    await _pumpInTabs(
      tester,
      phone: _phones[2],
      role: UserRole.customer,
      child: _opener((context) => showServiceDetailsSheet(context, service: _service)),
      routes: [
        GoRoute(
          path: '/pay',
          builder: (context, _) => Scaffold(
            body: TextButton(onPressed: () => leaveBookingFlowForBookings(context), child: const Text('View my bookings')),
          ),
        ),
      ],
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    tester.element(find.text('Lash lift').first).push('/pay');
    await tester.pumpAndSettle();

    await tester.tap(find.text('View my bookings'));
    await tester.pumpAndSettle();

    expect(find.text('My bookings').hitTestable(), findsOneWidget);
    expect(find.text('Lash lift', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
