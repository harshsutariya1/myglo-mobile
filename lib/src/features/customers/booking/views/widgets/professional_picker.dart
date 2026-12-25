import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/widgets/app_avatar.dart';
import '../../../../../core/widgets/skeleton/skeletons.dart';
import '../../../../shared/professionals/models/professional.dart';

/// Label for taking whoever is free.
const String anyProfessionalLabel = 'Anyone';

/// A row of faces to choose who the booking is with, starting with
/// [anyProfessionalLabel]. Scrolls sideways when the team doesn't fit, and
/// runs to the screen edges ([edgePadding] is the page's own margin).
class ProfessionalPicker extends StatelessWidget {
  const ProfessionalPicker({
    super.key,
    required this.professionals,
    required this.selectedId,
    required this.onSelected,
    this.edgePadding = 20,
  });

  final List<Professional> professionals;

  /// Null for anyone.
  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final double edgePadding;

  static const double _itemWidth = 84;
  static const double _avatarSize = 60;

  void _select(String? id) {
    if (id == selectedId) return;
    HapticFeedback.selectionClick();
    onSelected(id);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: edgePadding - 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Face(
            label: anyProfessionalLabel,
            semanticLabel: 'Anyone who is free',
            selected: selectedId == null,
            onTap: () => _select(null),
            child: const _AnyoneAvatar(size: _avatarSize),
          ),
          for (final person in professionals)
            _Face(
              label: person.name,
              detail: person.title,
              semanticLabel: [person.name, ?person.title].join(', '),
              selected: person.id == selectedId,
              onTap: () => _select(person.id),
              child: AppAvatar(name: person.name, url: person.photoUrl, size: _avatarSize),
            ),
        ],
      ),
    );
  }
}

class _AnyoneAvatar extends StatelessWidget {
  const _AnyoneAvatar({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(Icons.groups_rounded, size: size * 0.46, color: scheme.secondary),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face({
    required this.label,
    this.detail,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final String? detail;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: ProfessionalPicker._itemWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2.5),
                      ),
                      child: child,
                    ),
                    if (selected)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          decoration: BoxDecoration(color: scheme.surface, shape: BoxShape.circle),
                          padding: const EdgeInsets.all(1.5),
                          child: Icon(Icons.check_circle_rounded, size: 20, color: scheme.primary),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, height: 1.35, color: scheme.onSurface.withValues(alpha: 0.55)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Placeholder with the footprint of a [ProfessionalPicker].
class ProfessionalPickerSkeleton extends StatelessWidget {
  const ProfessionalPickerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Shimmer(
      child: Row(
        children: [
          SkeletonBox.circle(size: 66),
          SizedBox(width: 18),
          SkeletonBox.circle(size: 66),
          SizedBox(width: 18),
          SkeletonBox.circle(size: 66),
        ],
      ),
    );
  }
}
