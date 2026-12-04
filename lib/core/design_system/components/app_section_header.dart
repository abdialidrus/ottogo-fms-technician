import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

/// Layout depends on actual parent constraints and effective title scaling.
final class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    required this.title,
    this.supportingText,
    this.trailing,
    super.key,
  });

  final String title;
  final String? supportingText;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge;
    final fontSize = style?.fontSize ?? 22;
    final scaling = MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
    final heading = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: style)),
        if (supportingText != null) ...[
          const SizedBox(height: AppTokens.spaceXs),
          Text(supportingText!),
        ],
      ],
    );
    final action = trailing;
    if (action == null) return heading;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (!width.isFinite || width < 400 || scaling >= 1.5) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading,
            const SizedBox(height: AppTokens.spaceMd),
            action,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: heading),
          const SizedBox(width: AppTokens.spaceMd),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * .4),
            child: action,
          ),
        ],
      );
    });
  }
}
