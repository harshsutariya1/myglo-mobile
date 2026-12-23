import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The app's "book" call to action ("Book now", "Book this look"), in the same
/// solid ink as the buttons inside the booking flow it opens.
///
/// Fills the width it is given. The label shrinks rather than being cut off
/// on narrow phones or with large system text.
class BookingButton extends StatelessWidget {
  const BookingButton({super.key, required this.label, required this.onPressed, this.height = 52});

  static const double radius = 14;

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return SizedBox(
      height: height,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: scheme.onSurface,
          foregroundColor: scheme.surface,
          disabledBackgroundColor: scheme.onSurface.withValues(alpha: 0.12),
          disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.38),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
          // A button's text style replaces the theme's rather than merging with
          // it, so without the family this would be the phone's system font.
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false)),
      ),
    );
  }
}
