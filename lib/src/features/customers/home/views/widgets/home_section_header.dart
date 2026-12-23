import 'package:flutter/material.dart';

import '../../../../../core/theme/app_theme.dart';

/// Title (and optional subtitle) above a home section.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.2,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (subtitle case final subtitle?) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(fontSize: 13.5, color: scheme.onSurface.withValues(alpha: 0.55)),
          ),
        ],
      ],
    );
  }
}
