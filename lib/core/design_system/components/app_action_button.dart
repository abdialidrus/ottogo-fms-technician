import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

/// The caller owns busy state and admission. No internal asynchronous work.
final class AppActionButton extends StatelessWidget {
  const AppActionButton({
    required this.label,
    required this.onPressed,
    required this.loadingLabel,
    this.loading = false,
    this.icon,
    super.key,
  });

  final String label;
  final String loadingLabel;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: loading ? null : onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, AppTokens.minTouchTarget),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
    ),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTokens.spaceSm,
      runSpacing: AppTokens.spaceXs,
      children: [
        if (loading)
          const ExcludeSemantics(
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (icon != null)
          ExcludeSemantics(child: Icon(icon)),
        Text(loading ? loadingLabel : label, textAlign: TextAlign.center),
      ],
    ),
  );
}
