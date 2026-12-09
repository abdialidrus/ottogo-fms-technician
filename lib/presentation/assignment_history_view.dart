import 'package:flutter/material.dart';
import '../domain/device_assignment.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/generated/app_localizations_id.dart';
import 'adaptive_layout.dart';

/// Pure presentation; only supply an authorized, validated history.
/// Not yet registered in the operational workspace.
class AssignmentHistoryView extends StatelessWidget {
  const AssignmentHistoryView({super.key, required this.history, this.loading = false,
    this.error = false, this.onRefresh});
  final DeviceAssignmentHistory? history;
  final bool loading, error;
  final VoidCallback? onRefresh;

  String _date(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final format = MaterialLocalizations.of(context);
    return '${format.formatMediumDate(local)} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: true)}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      AppLocalizationsId(); // Compatibility for standalone legacy widget fixtures.
    final records = history?.records ?? const <DeviceAssignmentRecord>[];
    return AdaptiveContent(child: ListView(padding: const EdgeInsets.all(16), children: [
      Text(strings.demoAssignmentHistory, style: Theme.of(context).textTheme.headlineSmall),
      if (onRefresh != null) Align(alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(onPressed: loading ? null : onRefresh,
          icon: const Icon(Icons.refresh), label: Text(strings.refresh))),
      if (loading) const LinearProgressIndicator(),
      if (error) Text(strings.assignmentHistoryError),
      if (history != null) ...[
        Text(strings.assignmentHistoryFetched(_date(context, history!.fetchedAt))),
        Text(strings.assignmentHistoryCoverage),
        if (records.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(strings.assignmentHistoryEmpty)),
        for (final record in records) Padding(padding: const EdgeInsets.only(top: 12),
          child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(record.deviceModel ?? strings.assignmentHistoryModelMissing,
                style: Theme.of(context).textTheme.titleMedium),
              Text(record.deviceExternalId ?? strings.assignmentHistoryExternalMissing),
              const SizedBox(height: 8),
              Text(record.inconsistentPeriod ? strings.assignmentHistoryPeriodReview :
                record.active ? strings.assignmentHistoryRelationActive : strings.assignmentHistoryRelationInactive),
              const SizedBox(height: 12),
              AdaptiveCards(children: [
                _Field(label: strings.assignmentHistoryAssigned, value:_date(context,record.assignedAt)),
                _Field(label: strings.assignmentHistoryUnassigned, value:record.unassignedAt == null ?
                  strings.assignmentHistoryNotRecorded : _date(context,record.unassignedAt!)),
                _Field(label: strings.assignmentHistoryMasterStatus, value: record.deviceActive ? strings.assignmentHistoryActive : strings.assignmentHistoryInactive),
                _Field(label: strings.assignmentHistoryProtocol, value: record.deviceProtocol ?? strings.assignmentHistoryUnavailable),
              ]),
            ],
          )))),
      ] else if (!loading && !error)
        Text(strings.assignmentHistoryNoSnapshot),
    ]));
  }
}
class _Field extends StatelessWidget {
  const _Field({required this.label,required this.value});
  final String label,value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment:CrossAxisAlignment.start,
    children:[Text(label,style:Theme.of(context).textTheme.bodySmall),Text(value)]);
}
