import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';

/// Only for route-owned synthetic drafts. Does not persist, clear or submit
/// anything. Explicit confirmation permits a normal route pop; the route
/// owner disposes its temporary state. Not protection against process death.
final class DemoTemporaryExitGuard extends StatefulWidget {
  const DemoTemporaryExitGuard({
    required this.hasChanges,
    required this.busy,
    required this.notice,
    required this.child,
    super.key,
  });

  final bool hasChanges;
  final bool busy;
  final String notice;
  final Widget child;

  @override
  State<DemoTemporaryExitGuard> createState() =>
      _DemoTemporaryExitGuardState();
}

final class _DemoTemporaryExitGuardState
    extends State<DemoTemporaryExitGuard> {
  bool _confirming = false;

  Future<void> _leave() async {
    if (!mounted || _confirming || widget.busy ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    // Capture the actual route, not whichever route may later be current.
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (!widget.hasChanges) return;
    setState(() => _confirming = true);
    try {
      final strings = AppLocalizations.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.demoTemporaryExitTitle),
          content: Text(widget.notice),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.demoTemporaryExitConfirm),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || widget.busy ||
          route?.isCurrent != true || !navigator.mounted ||
          !identical(ModalRoute.of(context), route)) {
        return;
      }
      // Explicit pop, not maybePop: the user just approved leaving the
      // guarded route. Never pop an unrelated dialog or replacement route.
      navigator.pop();
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !widget.busy && !widget.hasChanges && !_confirming,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_leave());
    },
    child: widget.child,
  );
}
