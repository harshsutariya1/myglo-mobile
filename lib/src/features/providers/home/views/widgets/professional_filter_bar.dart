import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../../../core/widgets/app_avatar.dart';
import '../../../../shared/professionals/models/professional.dart';

/// Chips that narrow the appointments to one professional. Only worth
/// showing when more than one person works at the salon.
class ProfessionalFilterBar extends StatelessWidget {
  const ProfessionalFilterBar({super.key, required this.team, required this.selectedId, required this.onChanged});

  final List<Professional> team;

  /// Null shows everyone's.
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        itemCount: team.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final person = index == 0 ? null : team[index - 1];
          return _FilterChip(
            label: person?.firstName ?? 'Everyone',
            avatar: person == null ? null : AppAvatar(name: person.name, url: person.photoUrl, size: 28),
            selected: person?.id == selectedId,
            onTap: () {
              if (person?.id == selectedId) return;
              HapticFeedback.selectionClick();
              onChanged(person?.id);
            },
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.avatar, required this.selected, required this.onTap});

  final String label;
  final Widget? avatar;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Center(
        child: Material(
          color: selected ? scheme.onSurface : scheme.surface,
          shape: StadiumBorder(
            side: BorderSide(color: selected ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.12)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: EdgeInsets.only(left: avatar == null ? 16 : 6, right: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (avatar != null) ...[avatar!, const SizedBox(width: 8)],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: selected ? scheme.surface : scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
