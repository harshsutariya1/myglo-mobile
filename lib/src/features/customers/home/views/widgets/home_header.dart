import 'package:flutter/material.dart';

import '../../../../../core/constants/app_assets.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../shared/notifications/views/notification_bell.dart';
import '../welcome_greeting.dart';
import 'home_location_picker.dart';

/// The home app bar: "Good evening" with the brand underline, then the
/// location selector and the notification bell.
///
/// The greeting scales down to the space beside the buttons, so all of it
/// shows on every phone and at every system text size.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.now});

  /// The greeting's size when there's room for it.
  static const double greetingFontSize = 30;

  /// Device wall clock, for the time-of-day greeting.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.topStart,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    timeOfDayGreeting(now),
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: greetingFontSize,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                      color: context.colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                ExcludeSemantics(
                  child: Image.asset(AppAssets.underlineGraphic, width: 84, fit: BoxFit.contain),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        const _HeaderAction(child: HomeLocationButton()),
        const SizedBox(width: 8),
        const _HeaderAction(child: NotificationBell(size: 24)),
      ],
    );
  }
}

/// The round, softly shadowed frame around each app bar button.
class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: scheme.surface,
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(color: AppTheme.darkRed.withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 4)),
        ],
      ),
      child: child,
    );
  }
}
