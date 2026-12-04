import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';
import 'app_action_button.dart';

final class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    required this.title,
    required this.message,
    required this.icon,
    this.actionLabel,
    this.onAction,
    super.key,
  }) : assert((actionLabel == null) == (onAction == null),
        'Provide the action label and callback together.');

  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppTokens.spaceLg),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 40,
          color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: AppTokens.spaceMd),
        Semantics(header: true, child: Text(title,
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center)),
        const SizedBox(height: AppTokens.spaceSm),
        Text(message, textAlign: TextAlign.center),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: AppTokens.spaceLg),
          AppActionButton(label: actionLabel!, loadingLabel: actionLabel!,
            onPressed: onAction),
        ],
      ],
    ),
  );
}
