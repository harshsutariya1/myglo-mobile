import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/routing/app_router.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../../providers/provider_profiles/models/service_catalog.dart';
import '../../../explore/views/widgets/listing_widgets.dart';

/// Category shortcuts in two rows; each opens search for that category.
///
/// The rows share the screen's width, so every category is in view. With
/// large text the columns keep room for their names and the two rows scroll
/// sideways together instead.
class HomeCategories extends StatelessWidget {
  const HomeCategories({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsets padding;

  static const int _rows = 2;
  static const double _minItemWidth = 74;
  static const double _iconSize = 64;

  @override
  Widget build(BuildContext context) {
    const categories = ServiceCatalog.categorySuggestions;
    final columns = (categories.length / _rows).ceil();
    final minItemWidth = math.max(_minItemWidth, MediaQuery.textScalerOf(context).scale(_minItemWidth));
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = math.max(minItemWidth, (constraints.maxWidth - padding.horizontal) / columns);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var row = 0; row < _rows; row++) ...[
                if (row > 0) const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final category in categories.skip(row * columns).take(columns))
                      _CategoryItem(category: category, width: itemWidth),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CategoryItem extends StatelessWidget {
  const _CategoryItem({required this.category, required this.width});

  final String category;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Semantics(
      button: true,
      label: 'Search $category',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          HapticFeedback.selectionClick();
          context.pushNamed(AppRoute.providerSearch.name, queryParameters: {'q': category});
        },
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              Container(
                width: HomeCategories._iconSize,
                height: HomeCategories._iconSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppTheme.peach.withValues(alpha: 0.42),
                      AppTheme.primaryPink.withValues(alpha: 0.16),
                    ],
                  ),
                  border: Border.all(color: AppTheme.primaryPink.withValues(alpha: 0.14)),
                ),
                child: Icon(serviceCategoryIcon(category), size: 26, color: scheme.secondary),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  category,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
