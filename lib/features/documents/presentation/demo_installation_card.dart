import 'package:flutter/material.dart';

import '../../../l10n/app_formats.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/demo_installation_review.dart';

/// Displays the context, not a permission or verified unit-to-document match.
final class DemoInstallationCard extends StatelessWidget {
  const DemoInstallationCard({super.key, required this.installation, this.review});
  final DemoInstallationContext installation;
  final DemoInstallationReview? review;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Card(child: Padding(padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.demoInstallationContext, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(s.localCompleted),
        Text('${s.vehicleIdentity}: ${installation.unit.isEmpty ? '—' : installation.unit}'),
        Text('${s.workDeviceIdentity}: ${installation.device.isEmpty ? '—' : installation.device}'),
        Text('${s.demoWorkReference}: ${installation.workId} · r${installation.revision}'),
        Text(AppFormats.dateTime(installation.completedAt.toLocal(), Localizations.localeOf(context))),
        if (review case final selected?) ...[
          const SizedBox(height: 8),
          Text('${selected.documentId} · ${selected.documentRevision}'),
        ],
        const SizedBox(height: 8),
        Text(s.demoInstallationContextNotice),
      ])));
  }
}
