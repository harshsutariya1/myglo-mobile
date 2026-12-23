import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Quiet, opaque tones behind a photo that is loading, missing or broken.
///
/// Opaque so they read the same over a photo (Discover tiles) as on a page.
abstract final class PhotoPlaceholderColors {
  static Color background(ColorScheme scheme) =>
      Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.08), scheme.surface);

  static Color foreground(ColorScheme scheme) => scheme.onSurface.withValues(alpha: 0.65);
}

/// Up to two initials for [name], or an empty string when it has none.
String avatarInitials(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where((part) => part.isNotEmpty)
    .take(2)
    .map((part) => part.characters.first.toUpperCase())
    .join();

/// Round profile photo.
///
/// Plain neutral circle while the photo loads; initials (or [fallbackIcon])
/// when there is no photo or it can't be loaded. Decorative by default: the
/// name is nearly always written beside it.
class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    required this.name,
    required this.size,
    this.url,
    this.fallbackIcon,
  });

  final String name;
  final String? url;

  /// Diameter.
  final double size;

  /// Shown instead of initials when there is no photo.
  final IconData? fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final link = url?.trim() ?? '';
    final initials = avatarInitials(name);
    final foreground = PhotoPlaceholderColors.foreground(scheme);
    final fallback = Center(
      child: fallbackIcon != null || initials.isEmpty
          ? Icon(fallbackIcon ?? Icons.person_rounded, size: size * 0.5, color: foreground)
          : Text(
              initials,
              maxLines: 1,
              // Sized to the circle, not to the system text size.
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: size * 0.36, height: 1, fontWeight: FontWeight.w700, color: foreground),
            ),
    );

    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: ColoredBox(
            color: PhotoPlaceholderColors.background(scheme),
            child: link.isEmpty
                ? fallback
                : CachedNetworkImage(
                    imageUrl: link,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 200),
                    placeholder: (_, _) => const SizedBox.expand(),
                    errorWidget: (_, _, _) => fallback,
                  ),
          ),
        ),
      ),
    );
  }
}
