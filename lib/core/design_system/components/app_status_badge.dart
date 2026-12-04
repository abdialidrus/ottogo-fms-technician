import 'package:flutter/material.dart';

import '../theme/app_semantic_colors.dart';
import '../tokens/app_tokens.dart';

/// A presentation-only label. No status-to-tone mapping in this component.
final class AppStatusBadge extends StatelessWidget {
  const AppStatusBadge({
    required this.label,
    required this.tone,
    required this.icon,
    super.key,
  });

  final String label;
  final AppTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppSemanticColors.of(context).ofTone(tone);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.spaceSm, vertical: AppTokens.spaceXs,
        ),
        child: Wrap(
          spacing: AppTokens.spaceXs,
          runSpacing: AppTokens.spaceXs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ExcludeSemantics(child: Icon(icon, color: colors.foreground, size: 16)),
            Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: colors.foreground,
            )),
          ],
        ),
      ),
    );
  }
}
