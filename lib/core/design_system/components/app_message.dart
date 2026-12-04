import 'package:flutter/material.dart';

import '../theme/app_semantic_colors.dart';
import '../tokens/app_tokens.dart';

/// Caller supplies localized text and a meaningful icon.
final class AppMessage extends StatelessWidget {
  const AppMessage({
    required this.message,
    required this.tone,
    required this.icon,
    this.announce = false,
    super.key,
  });

  final String message;
  final AppTone tone;
  final IconData icon;
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final colors = AppSemanticColors.of(context).ofTone(tone);
    return Semantics(
      liveRegion: announce,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: Icon(icon, color: colors.foreground)),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(child: Text(message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.foreground,
                ),
              )),
            ],
          ),
        ),
      ),
    );
  }
}
