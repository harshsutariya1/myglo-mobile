import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myglo/src/core/theme/app_theme.dart';
import 'package:myglo/src/core/widgets/app_avatar.dart';
import 'package:myglo/src/core/widgets/booking_button.dart';
import 'package:myglo/src/features/shared/authentication/views/widgets/animated_password_field.dart';

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: Center(child: child)),
      ),
    );

Color _fill(WidgetTester tester) => tester
    .widget<ColoredBox>(find.descendant(of: find.byType(AppAvatar), matching: find.byType(ColoredBox)).first)
    .color;

void main() {
  group('AppAvatar', () {
    test('initials: up to two, whatever the spacing or script', () {
      expect(avatarInitials('Glow Studio'), 'GS');
      expect(avatarInitials('  michelle   zhang lee '), 'MZ');
      expect(avatarInitials('Cher'), 'C');
      expect(avatarInitials('👩‍🎤 Studio'), '👩‍🎤S');
      expect(avatarInitials('  '), '');
    });

    testWidgets('is a plain neutral circle, never brand pink', (tester) async {
      await tester.pumpWidget(_app(const AppAvatar(name: 'Glow Studio', size: 40)));
      final fill = _fill(tester);
      expect(fill.a, 1, reason: 'opaque, so it reads the same over a photo');
      expect(HSLColor.fromColor(fill).lightness, greaterThan(0.85));
      // Grey: the channels are nearly equal.
      expect((fill.r - fill.g).abs(), lessThan(0.03));
      expect((fill.r - fill.b).abs(), lessThan(0.03));
      expect(find.text('GS'), findsOneWidget);
    });

    testWidgets('shows only the neutral circle while the photo loads', (tester) async {
      await tester.pumpWidget(_app(const AppAvatar(name: 'Glow Studio', url: 'https://example.com/a.jpg', size: 40)));
      expect(find.text('GS'), findsNothing);
      expect(_fill(tester), PhotoPlaceholderColors.background(AppTheme.lightColorScheme));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('falls back to an icon without a name', (tester) async {
      await tester.pumpWidget(_app(const AppAvatar(name: '', url: ' ', size: 40)));
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    });
  });

  group('BookingButton', () {
    testWidgets('uses the booking flow’s ink, not pink', (tester) async {
      await tester.pumpWidget(_app(BookingButton(label: 'Book now', onPressed: () {})));
      final style = tester.widget<FilledButton>(find.byType(FilledButton)).style!;
      expect(style.backgroundColor!.resolve({}), AppTheme.lightColorScheme.onSurface);
      expect(style.foregroundColor!.resolve({}), AppTheme.lightColorScheme.surface);
      expect(
        tester.renderObject<RenderParagraph>(find.text('Book now')).text.style!.fontFamily,
        AppTheme.fontFamily,
        reason: 'the app’s font, not the phone’s',
      );
    });

    testWidgets('shrinks its label instead of cutting it off', (tester) async {
      await tester.pumpWidget(
        _app(SizedBox(width: 130, child: BookingButton(label: 'Book this look', onPressed: () {})), textScale: 2),
      );
      expect(tester.takeException(), isNull);
      final button = tester.getRect(find.byType(FilledButton));
      final label = tester.getRect(find.text('Book this look'));
      expect(label.left, greaterThanOrEqualTo(button.left));
      expect(label.right, lessThanOrEqualTo(button.right));
    });
  });

  testWidgets('the password field has no "Account found" message', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(AnimatedPasswordField(animation: kAlwaysCompleteAnimation, controller: controller)));
    expect(find.text('Password'), findsOneWidget);
    expect(find.textContaining('Account found'), findsNothing);
  });
}
