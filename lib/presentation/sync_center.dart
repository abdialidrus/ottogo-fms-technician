import '../l10n/generated/app_localizations.dart';
import '../l10n/app_formats.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_status_badge.dart';
import '../core/design_system/components/app_empty_state.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import 'package:flutter/material.dart';
import '../core/domain/result/result.dart';
import '../domain/sync_operation.dart';
import '../features/fuel_calibration/domain/demo_fuel_draft_store.dart';
import '../domain/work_repository.dart';
import '../domain/work_session.dart';
import '../features/synchronization/domain/sync_projection.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';

String syncLabel(SyncStatus status, AppLocalizations strings) => switch (status) {
  SyncStatus.blocked => strings.syncBlocked,
  SyncStatus.pending => strings.syncPending,
  SyncStatus.inFlight => strings.syncInFlight,
  SyncStatus.retryScheduled => strings.syncRetryScheduled,
  SyncStatus.unknownOutcome => strings.syncUnknownOutcome,
  SyncStatus.conflict => strings.syncConflict,
  SyncStatus.rejected => strings.syncRejected,
  SyncStatus.confirmed => strings.syncConfirmed,
};

String syncDescription(SyncStatus status, AppLocalizations strings) => switch (status) {
  SyncStatus.blocked => strings.syncBlockedDetail,
  SyncStatus.pending => strings.syncPendingDetail,
  SyncStatus.inFlight => strings.syncInFlightDetail,
  SyncStatus.retryScheduled => strings.syncRetryScheduledDetail,
  SyncStatus.unknownOutcome => strings.syncUnknownOutcomeDetail,
  SyncStatus.conflict => strings.syncConflictDetail,
  SyncStatus.rejected => strings.syncRejectedDetail,
  SyncStatus.confirmed => strings.syncConfirmedDetail,
};

String _reasonLabel(SyncReviewReason reason, AppLocalizations s) =>
    switch (reason) {
      SyncReviewReason.interrupted => s.syncReasonInterrupted,
      SyncReviewReason.missingReceipt => s.syncReasonMissingReceipt,
      SyncReviewReason.outcomeUnknown => s.syncUnknownOutcomeDetail,
      SyncReviewReason.notApplied => s.syncReasonNotApplied,
      SyncReviewReason.retryLimit => s.syncReasonRetryLimit,
      SyncReviewReason.conflict => s.syncConflictDetail,
      SyncReviewReason.rejected => s.syncRejectedDetail,
      SyncReviewReason.unspecified => s.syncReasonUnspecified,
    };

String _issueLabel(SyncIntegrityIssue issue, AppLocalizations s) =>
    switch (issue) {
      SyncIntegrityIssue.invalidIdentity => s.syncIssueIdentity,
      SyncIntegrityIssue.duplicateOperation ||
      SyncIntegrityIssue.duplicateSessionOperation => s.syncIssueDuplicate,
      SyncIntegrityIssue.missingSession => s.syncIssueMissingWork,
      SyncIntegrityIssue.ambiguousSession => s.syncIssueDuplicate,
      SyncIntegrityIssue.incompleteSession => s.syncIssueIncompleteWork,
      SyncIntegrityIssue.invalidAttempts => s.syncIssueAttempts,
      SyncIntegrityIssue.missingClaim => s.syncIssueClaim,
      SyncIntegrityIssue.missingSchedule => s.syncIssueSchedule,
      SyncIntegrityIssue.missingReceipt => s.syncReasonMissingReceipt,
    };

class SyncCenter extends StatefulWidget {
  const SyncCenter({super.key, required this.operations, required this.sessions,
    required this.onOpen, required this.busy, this.stale = false,
    this.fuelDrafts, this.onOpenFuel, this.onOpenCompleted});
  final Result<DemoFuelDraftSummary>? fuelDrafts;
  final VoidCallback? onOpenFuel;
  final VoidCallback? onOpenCompleted;
  final List<PendingOperation> operations;
  final List<WorkSession> sessions;
  final Future<void> Function(WorkSession) onOpen;
  final bool busy;
  final bool stale;

  @override
  State<SyncCenter> createState() => _SyncCenterState();
}

class _SyncCenterState extends State<SyncCenter> {
  SyncStatus? _filter;
  bool _attentionOnly = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final projection = projectDemoSync(operations: widget.operations, sessions: widget.sessions);
    final counts = projection.counts;
    final records = projection.filtered(_filter, attentionOnly: _attentionOnly);
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: records.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppSectionHeader(title: strings.syncHeading),
            const SizedBox(height: 8),
            AppMessage(message: '${strings.dispatchDisabled} — ${strings.dispatchDemoNotice}',
              tone: AppTone.info, icon: Icons.lock_outline),
            const SizedBox(height: 8),
            if (widget.stale)
              AppMessage(message: strings.syncStale, tone: AppTone.warning, icon: Icons.warning_amber),
            Text(strings.syncSummary(AppFormats.count(counts[SyncStatus.blocked]!, locale),
              AppFormats.count(projection.reconciliationCount, locale), AppFormats.count(counts[SyncStatus.confirmed]!, locale))),
            Text(strings.syncLocalNotice),
            if (projection.missingOutboxCount > 0) ...[
              AppMessage(
                message: '${strings.syncMissingOutbox}: ${AppFormats.count(projection.missingOutboxCount, locale)}',
                tone: AppTone.warning, icon: Icons.warning_amber),
              if (widget.onOpenCompleted != null)
                TextButton(onPressed: widget.busy || widget.stale
                  ? null : widget.onOpenCompleted, child: Text(strings.syncReviewCompleted)),
            ],
            if (widget.fuelDrafts case Ok<DemoFuelDraftSummary>(:final value)) ...[
              const SizedBox(height: 12),
              Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(strings.syncFuelDrafts, style: Theme.of(context).textTheme.titleMedium),
                  Text('${strings.syncFuelCalibrationCount}: ${AppFormats.count(value.calibrationCount, locale)}'),
                  Text('${strings.syncFuelProposalCount}: ${AppFormats.count(value.proposalCount, locale)}'),
                  Text(strings.syncFuelNotQueued),
                  if (widget.onOpenFuel != null)
                    TextButton(onPressed: widget.busy || widget.stale
                      ? null : widget.onOpenFuel, child: Text(strings.fuelHeading)),
                ]))),
            ] else if (widget.fuelDrafts is Err<DemoFuelDraftSummary>)
              AppMessage(message: strings.syncFuelReadFailed,
                tone: AppTone.warning, icon: Icons.warning_amber),
            const SizedBox(height: 12),
            DropdownButtonFormField<SyncStatus>(
              key: ValueKey(_filter), initialValue: _filter,
              isExpanded: true, itemHeight: null,
              decoration: InputDecoration(labelText: strings.syncFilter),
              hint: Text(strings.allStatuses),
              items: SyncStatus.values.map((s) => DropdownMenuItem(
                value: s, child: Text(strings.syncStatusCount(syncLabel(s, strings), AppFormats.count(counts[s]!, locale))))).toList(),
              onChanged: (value) => setState(() => _filter = value)),
            FilterChip(
              label: Text('${strings.syncAttentionOnly} (${AppFormats.count(projection.attentionCount, locale)})'),
              selected: _attentionOnly,
              onSelected: (value) => setState(() => _attentionOnly = value)),
            if (_filter != null || _attentionOnly)
              TextButton(onPressed: () => setState(() {
                _filter = null;
                _attentionOnly = false;
              }), child: Text(strings.showAllStatuses)),
            if (records.isEmpty) AppEmptyState(title: projection.rows.isEmpty ? strings.syncEmpty : strings.syncEmptyFilter,
              message: strings.syncLocalNotice, icon: Icons.cloud_off_outlined),
          ]);
        }
        final row = records[index - 1];
        final session = row.session;
        return Card(child: Padding(padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(contentPadding: EdgeInsets.zero,
              leading: Icon(row.needsReconciliation || row.status == SyncStatus.conflict ?
                  Icons.warning_amber : Icons.cloud_off_outlined),
              title: Text(session == null ? strings.localSession : strings.workTileTitle(kindLabel(session.kind, strings: strings), session.unit.isEmpty ? strings.noUnit : session.unit)),
              subtitle: Align(alignment: AlignmentDirectional.centerStart, child: AppStatusBadge(
                label: syncLabel(row.status, strings),
                tone: row.needsReconciliation || row.status == SyncStatus.conflict || row.status == SyncStatus.rejected ? AppTone.warning : AppTone.info,
                icon: row.needsReconciliation || row.status == SyncStatus.conflict || row.status == SyncStatus.rejected ? Icons.warning_amber : Icons.cloud_off_outlined))),
            if (row.inconsistent)
              Text(strings.syncInconsistent)
            else Text(syncDescription(row.status, strings)),
            const SizedBox(height: 8),
            Text(strings.syncAttempts(row.attempts == null ? strings.invalidValue : AppFormats.count(row.attempts!, locale))),
            if (row.scheduledAt != null)
              Text(strings.syncScheduleUtc(AppFormats.dateTime(row.scheduledAt!.toUtc(), locale))),
            if (!widget.busy && !widget.stale)
              ExpansionTile(
                // Do not retain a previous row's expansion across refresh.
                key: ValueKey((widget.operations, widget.sessions, index, _filter, _attentionOnly)),
                tilePadding: EdgeInsets.zero,
                title: Text(strings.syncOperationDetail),
                children: [
                  Align(alignment: AlignmentDirectional.centerStart,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${strings.syncRecordedUtc}: ${AppFormats.dateTime(row.createdAt, locale)}'),
                      if (session != null) ...[
                        Text('${strings.masterRecordId}: ${session.id}'),
                        Text(strings.updatedUtc(AppFormats.dateTime(session.updatedAt.toUtc(), locale))),
                      ],
                      if (row.inconsistent) ...[
                        Text(strings.syncInconsistent),
                        for (final issue in row.issues) Text('• ${_issueLabel(issue, strings)}'),
                      ] else ...[
                        Text(_reasonLabel(row.reason, strings)),
                        Text(syncDescription(row.status, strings)),
                      ],
                      const SizedBox(height: 8),
                      Text(strings.syncReviewReadOnly),
                      const SizedBox(height: 8),
                    ])),
                ],
              ),
            if (session != null && row.mayOpen)
              TextButton(onPressed: widget.busy || widget.stale ? null : () => widget.onOpen(session),
                child: Text(strings.openWorkRecord)),
          ])));
      });
  }
}
