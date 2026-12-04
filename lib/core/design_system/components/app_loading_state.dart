import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

/// Inline state, not a modal overlay. Host owns screen/scroll constraints.
final class AppLoadingState extends StatelessWidget {
  const AppLoadingState({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: label,
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: AppTokens.spaceMd),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
