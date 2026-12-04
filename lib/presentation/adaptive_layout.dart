import 'package:flutter/material.dart';

import '../core/design_system/tokens/app_tokens.dart';

enum LayoutWidth { compact, medium, expanded }

/// Logical layout constraints, not hardware identity or orientation.
abstract final class TechnicianLayout {
  static const compactEnd = 600.0;
  static const expandedStart = 840.0;
  static const railStart = 720.0;
  static const formMaxWidth = 720.0;
  static const contentMaxWidth = 1120.0;
  static const cameraMaxWidth = 900.0;

  static LayoutWidth widthClass(double width) => width < compactEnd
    ? LayoutWidth.compact : width < expandedStart ? LayoutWidth.medium : LayoutWidth.expanded;

  // Keep bottom navigation in short windows and at large accessibility scales.
  static bool useRail(double width, double height, double textScale) =>
    width >= railStart && height >= 640 && textScale <= 1.5;

  static double inset(double width) => widthClass(width) == LayoutWidth.compact ? AppTokens.spaceLg : AppTokens.spaceXl;

  static int cardColumns(double width, double textScale) =>
    width >= compactEnd && textScale <= 1.5 ? 2 : 1;
}

/// Constrains a bounded page/scroll view without introducing another scrollable.
class AdaptiveContent extends StatelessWidget {
  const AdaptiveContent({super.key, required this.child,
    this.maxWidth = TechnicianLayout.contentMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, height: double.infinity, child: child)));
}

/// Natural card height avoids fixed aspect-ratio grid clipping at larger text sizes.
class AdaptiveCards extends StatelessWidget {
  const AdaptiveCards({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final columns = TechnicianLayout.cardColumns(constraints.maxWidth,
      MediaQuery.textScalerOf(context).scale(16) / 16);
    const gap = AppTokens.spaceMd;
    final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
    return Wrap(spacing: gap, runSpacing: gap,
      children: [for (final child in children) SizedBox(width: width, child: child)]);
  });
}
