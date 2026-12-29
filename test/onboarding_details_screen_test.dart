import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myglo/src/core/theme/app_theme.dart';
import 'package:myglo/src/features/shared/authentication/controllers/onboarding_controller.dart';
import 'package:myglo/src/features/shared/authentication/controllers/session_actions.dart';
import 'package:myglo/src/features/shared/authentication/models/user_role.dart';
import 'package:myglo/src/features/shared/authentication/views/screens/onboarding_details_screen.dart';

class _FakeSessionActions implements SessionActions {
  var signOuts = 0;
  Object? signOutError;

  @override
  Future<void> signOut() async {
    signOuts++;
    if (signOutError != null) throw signOutError!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records the submitted phone number, then fails so the screen stays put.
class _FakeOnboarding extends OnboardingController {
  final phones = <String?>[];

  @override
  Future<void> submitDetails({
    required UserRole role,
    required String firstName,
    required String lastName,
    required String? phone,
    required String? providerName,
    required String? addressText,
    required File? profileImage,
  }) async {
    phones.add(phone);
    state = AsyncError('not saved in tests', StackTrace.empty);
  }
}

final _logOut = find.byTooltip('Log out');

Future<_FakeSessionActions> _pump(WidgetTester tester, UserRole role, {double textScale = 1, _FakeOnboarding? onboarding}) async {
  // A small phone, where the app bar is tightest.
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final session = _FakeSessionActions();
  final router = GoRouter(
    initialLocation: '/details',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold(body: Text('splash'))),
      GoRoute(path: '/details', builder: (context, state) => OnboardingDetailsScreen(role: role)),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionActionsProvider.overrideWithValue(session),
        if (onboarding != null) onboardingControllerProvider.overrideWith(() => onboarding),
      ],
      child: MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

Future<void> _continue(WidgetTester tester) async {
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

/// Fills in the visible step's text fields, if it has any, and moves on.
Future<void> _completeStep(WidgetTester tester) async {
  final fields = find.byType(TextFormField);
  for (var i = 0; i < fields.evaluate().length; i++) {
    await tester.enterText(fields.at(i), 'Example');
  }
  await _continue(tester);
}

void main() {
  // The real font: the test font is far wider, so nothing would fit.
  setUpAll(() async {
    final loader = FontLoader(AppTheme.fontFamily);
    for (final weight in ['Regular', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/mulish/Mulish-$weight.ttf'));
    }
    await loader.load();
  });

  for (final (role, steps) in [(UserRole.customer, 3), (UserRole.provider, 5)]) {
    testWidgets('every ${role.name} step offers log out', (tester) async {
      await _pump(tester, role);

      for (var step = 0; step < steps; step++) {
        expect(_logOut, findsOneWidget, reason: 'step $step');
        expect(find.byIcon(Icons.arrow_back), step == 0 ? findsNothing : findsOneWidget, reason: 'step $step');
        if (step < steps - 1) await _completeStep(tester);
      }
    });

    testWidgets('only the ${role.name} picture step can be skipped', (tester) async {
      await _pump(tester, role);

      for (var step = 0; step < steps; step++) {
        expect(find.text('Maybe later'), step == steps - 2 ? findsOneWidget : findsNothing, reason: 'step $step');
        if (step < steps - 1) await _completeStep(tester);
      }
    });
  }

  group('phone number', () {
    Future<_FakeOnboarding> pumpPhoneStep(WidgetTester tester, {double textScale = 1}) async {
      final onboarding = _FakeOnboarding();
      await _pump(tester, UserRole.customer, textScale: textScale, onboarding: onboarding);
      await _completeStep(tester);
      await _completeStep(tester);
      return onboarding;
    }

    testWidgets('defaults to Australia and saves the full number', (tester) async {
      final onboarding = await pumpPhoneStep(tester, textScale: 1.5);
      expect(find.text('+61'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _continue(tester);
      expect(find.text('Phone number is required'), findsOneWidget);
      expect(onboarding.phones, isEmpty);

      await tester.enterText(find.byType(TextFormField), '0412 345 678');
      await _continue(tester);
      expect(onboarding.phones, ['+61412345678']);
    });

    testWidgets('another country can be searched for and chosen', (tester) async {
      final onboarding = await pumpPhoneStep(tester);
      await tester.tap(find.text('+61'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Search country or code'), 'india');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'India'));
      await tester.pumpAndSettle();
      expect(find.text('+91'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '98765 43210');
      await _continue(tester);
      expect(onboarding.phones, ['+919876543210']);
    });

    testWidgets('an autofilled international number sets the country', (tester) async {
      final onboarding = await pumpPhoneStep(tester);
      await tester.enterText(find.byType(TextFormField), '+64 21 123 4567');
      await tester.pumpAndSettle();
      expect(find.text('+64'), findsOneWidget);
      expect(find.text('211234567'), findsOneWidget);

      await _continue(tester);
      expect(onboarding.phones, ['+64211234567']);
    });
  });

  testWidgets('the app bar fits with large text', (tester) async {
    await _pump(tester, UserRole.customer, textScale: 1.5);
    await _completeStep(tester);

    expect(find.text('Maybe later'), findsOneWidget);
    expect(_logOut.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back returns to the previous step', (tester) async {
    await _pump(tester, UserRole.customer);
    await _completeStep(tester);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.text('Example'), findsNWidgets(2));
  });

  testWidgets('log out asks first, then signs out', (tester) async {
    final session = await _pump(tester, UserRole.customer);

    await tester.tap(_logOut);
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.signOuts, 0);

    await tester.tap(_logOut);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(session.signOuts, 1);
    expect(find.text('splash'), findsOneWidget);
  });

  testWidgets('a failed log out says so and keeps what was typed', (tester) async {
    final session = await _pump(tester, UserRole.customer);
    session.signOutError = Exception('offline');
    await tester.enterText(find.byType(TextFormField).first, 'Example');

    await tester.tap(_logOut);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't log you out. Please try again."), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed, isNotNull);
  });
}
