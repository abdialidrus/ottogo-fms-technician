import 'package:flutter/material.dart';

import '../theme/app_semantic_colors.dart';
import '../tokens/app_tokens.dart';
import 'app_action_button.dart';
import 'app_message.dart';

/// Accepts safe caller-localized strings, never raw exceptions or response data.
final class AppErrorState extends StatelessWidget {
  const AppErrorState({
    required this.title,
    required this.message,
    this.retryLabel,
    this.onRetry,
    super.key,
  }) : assert((retryLabel == null) == (onRetry == null),
        'Provide the retry label and callback together.');

  final String title;
  final String message;
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppTokens.spaceLg),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title,
          style: Theme.of(context).textTheme.titleLarge)),
        const SizedBox(height: AppTokens.spaceSm),
        AppMessage(message: message, tone: AppTone.danger,
          icon: Icons.error_outline),
        if (retryLabel != null && onRetry != null) ...[
          const SizedBox(height: AppTokens.spaceLg),
          AppActionButton(label: retryLabel!, loadingLabel: retryLabel!,
            onPressed: onRetry),
        ],
      ],
    ),
  );
}
