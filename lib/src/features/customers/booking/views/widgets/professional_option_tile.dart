import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/widgets/app_avatar.dart';
import '../../../../../core/widgets/skeleton/skeletons.dart';
import '../../../../shared/professionals/models/professional.dart';
import 'selectable_service_tile.dart' show SelectionCheck;

/// Label for taking whoever is free.
const String anyProfessionalLabel = 'Anyone';

/// One choice of who the booking is with.
///
/// Without [onSelected] it can't be chosen: [detail] then says why.
class ProfessionalOptionTile extends StatelessWidget {
  const ProfessionalOptionTile({
    super.key,
    required this.name,
    this.detail,
    required this.avatar,
    required this.selected,
    required this.onSelected,
  });

  /// Whoever is free.
  const ProfessionalOptionTile.anyone({super.key, this.detail, required this.selected, required this.onSelected})
      : name = anyProfessionalLabel,
        avatar = const AnyoneAvatar(size: avatarSize);

  ProfessionalOptionTile.person(
    Professional person, {
    super.key,
    String? detail,
    required this.selected,
    required this.onSelected,
  })  : name = person.name,
        detail = detail ?? person.title,
        avatar = AppAvatar(name: person.name, url: person.photoUrl, size: avatarSize);

  static const double avatarSize = 52;
  static const Duration _animation = Duration(milliseconds: 180);

  final String name;
  final String? detail;
  final Widget avatar;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final enabled = onSelected != null;
    final radius = BorderRadius.circular(20);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: [name, ?detail].join(', '),
      onTap: enabled && !selected ? onSelected : null,
      excludeSemantics: true,
      child: AnimatedContainer(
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
          child: InkWell(
            borderRadius: radius,
            onTap: enabled && !selected
                ? () {
                    HapticFeedback.selectionClick();
                    onSelected!();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Opacity(opacity: enabled ? 1 : 0.5, child: avatar),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.25,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface.withValues(alpha: enabled ? 1 : 0.5),
                          ),
                        ),
                        if (detail case final detail? when detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.35,
                              color: scheme.onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (enabled) ...[const SizedBox(width: 10), SelectionCheck(selected: selected, size: 24)],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands in for a face when the booking is with whoever is free.
class AnyoneAvatar extends StatelessWidget {
  const AnyoneAvatar({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(Icons.groups_rounded, size: size * 0.48, color: scheme.secondary),
    );
  }
}

/// Placeholder for a list of [ProfessionalOptionTile]s.
class ProfessionalOptionsSkeleton extends StatelessWidget {
  const ProfessionalOptionsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => const SkeletonBox(height: 78, borderRadius: 20),
      ),
    );
  }
}
