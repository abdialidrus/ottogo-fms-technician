import 'package:flutter/material.dart';

import '../../../domain/work_session.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/field_labels.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'work_kind_presentation.dart';

/// Read-only summary of one immutable local work snapshot.
final class WorkReviewSummary extends StatelessWidget {
  const WorkReviewSummary({required this.session, super.key});
  final WorkSession session;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    String number(num value) => measurementLabel(value, locale.languageCode);
    final rows = <(String, String)>[
      (s.workKind, kindLabel(session.kind, strings: s)),
      (s.vehicleIdentity, session.unit),
      if (session.vehicleReference case final reference?)
        (s.sampleSite, reference.site),
      (s.workDeviceIdentity, session.device),
      if (session.deviceReference case final reference?)
        (s.workLocalReference(reference.site), session.device),
      if (session.kind == WorkKind.installation) ...[
        (s.workPlacement, session.placement),
        (s.workConfigNotes, session.configurationNotes),
        (s.workReviewChecklist, '${installationChecklist.keys.where(session.checkedItems.contains).length}/${installationChecklist.length}'),
      ],
      if (session.kind == WorkKind.maintenance) ...[
        (s.workMaintenanceType, maintenanceTypes.containsKey(session.maintenanceType)
          ? maintenanceLabel(session.maintenanceType, s) : session.maintenanceType),
        (s.workSymptoms, session.symptoms),
        (s.workActions, session.actionsTaken),
        (s.workResult, session.resultNotes),
      ],
      if (session.kind == WorkKind.calibration) ...[
        (s.workTankCapacity, session.tankCapacity == null ? '' : '${number(session.tankCapacity!)} L'),
        (s.workSensorUnit, session.readingUnit),
        (s.workReviewPointCount, AppFormats.count(session.points.length, locale)),
      ],
      (s.workAdditionalNotes, session.notes),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (label, value) in rows)
        Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            Text(value.isEmpty ? '—' : value),
          ])),
      if (session.kind == WorkKind.installation)
        for (final key in installationChecklist.keys)
          Padding(padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(session.checkedItems.contains(key) ? Icons.check_circle_outline
                : Icons.radio_button_unchecked, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(checklistLabel(key, s))),
            ])),
      if (session.kind == WorkKind.calibration)
        for (final point in session.points)
          Padding(padding: const EdgeInsets.only(bottom: 6),
            child: Text('${number(point.volume)} L · ${number(point.reading)} ${session.readingUnit}')),
    ]);
  }
}
