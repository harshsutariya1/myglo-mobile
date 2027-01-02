import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import 'selectable_service_tile.dart' show SelectionCheck;

/// A selectable way to have the appointment (at the studio / at home).
///
/// Shows [child] underneath while selected.
class LocationOptionCard extends StatelessWidget {
  const LocationOptionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onSelected;

  /// Off while the choice can't be changed for a moment.
  final bool enabled;
  final Widget? child;

  static const Duration _animation = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final radius = BorderRadius.circular(22);

    void select() {
      HapticFeedback.selectionClick();
      onSelected();
    }

    final onTap = enabled && !selected ? select : null;

    return AnimatedContainer(
      duration: _animation,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? scheme.primary.withValues(alpha: 0.05) : scheme.surface,
        borderRadius: radius,
        border: Border.all(
          color: selected ? scheme.primary : scheme.onSurface.withValues(alpha: 0.09),
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Only the heading is the button: what's underneath has its own
            // controls.
            Semantics(
              button: true,
              selected: selected,
              enabled: enabled,
              inMutuallyExclusiveGroup: true,
              label: '$title. $subtitle',
              onTap: onTap,
              excludeSemantics: true,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, size: 22, color: scheme.secondary),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.35,
                                color: scheme.onSurface.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SelectionCheck(selected: selected, size: 24),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: _animation,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: selected && child != null
                  ? Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: child)
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
