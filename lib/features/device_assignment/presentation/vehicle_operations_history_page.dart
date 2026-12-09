import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../domain/vehicle.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/field_labels.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../../../presentation/assignment_history_view.dart';
import '../domain/vehicle_operations_read_source.dart';
import 'cubit/vehicle_operations_history_cubit.dart';

/// Explicit demo route. Operational source remains unregistered.
final class VehicleOperationsHistoryPage extends StatelessWidget {
  const VehicleOperationsHistoryPage({required this.source, required this.vehicle,
    required this.kind, super.key});
  final VehicleOperationsReadSource source;
  final Vehicle vehicle;
  final OperationsHistoryKind kind;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = VehicleOperationsHistoryCubit(source, vehicle.id, kind);
      unawaited(cubit.refresh());
      return cubit;
    },
    child: _HistoryBody(vehicle: vehicle, kind: kind),
  );
}

class _HistoryBody extends StatelessWidget {
  const _HistoryBody({required this.vehicle, required this.kind});
  final Vehicle vehicle;
  final OperationsHistoryKind kind;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<VehicleOperationsHistoryCubit>();
    final state = cubit.state;
    final locale = Localizations.localeOf(context);
    final assignment = kind == OperationsHistoryKind.assignment;
    final history = cubit.visible ? state.adjustments : null;
    String number(double? value, String unit) => value == null ? '—'
      : '${measurementLabel(value, locale.languageCode)} $unit';
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(assignment
      ? s.demoAssignmentHistory : s.demoAdjustmentHistory)),
      actions: [IconButton(tooltip: s.refresh, icon: const Icon(Icons.refresh),
        onPressed: !cubit.visible || state.busy ? null : cubit.refresh)]),
      body: SafeArea(child: !cubit.visible ? Center(child: Text(s.workspaceAccessBlocked))
        : assignment ? AssignmentHistoryView(history: state.assignment,
          loading: state.busy, error: state.failure != null)
        : AdaptiveContent(child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(vehicle.plateNumber ?? vehicle.id, style: Theme.of(context).textTheme.titleLarge),
          Text(s.demoAdjustmentNotice),
          if (state.busy) const LinearProgressIndicator(),
          if (state.failure != null) AppMessage(message: s.operationsHistoryFailed,
            tone: AppTone.warning, icon: Icons.warning_amber),
          if (history != null) ...[
            Text(s.operationsHistoryCount(history.items.length, history.total)),
            if (!history.isComplete) Text(s.operationsHistoryPartial),
            if (history.items.isEmpty) Text(s.assignmentHistoryEmpty),
            for (final log in history.items)
              Card(child: Padding(padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (log.createdAt case final date?)
                    Text(s.updatedUtc(AppFormats.dateTime(date.toUtc(), locale))),
                  Text('${s.demoHourmeter}: ${number(log.oldHourMeter, 'h')} → ${number(log.newHourMeter, 'h')}'),
                  Text('${s.demoOdometer}: ${number(log.oldOdometerKm, 'km')} → ${number(log.newOdometerKm, 'km')}'),
                  Text('${s.demoOdometerBase}: ${number(log.oldOdometerBaseKm, 'km')} → ${number(log.newOdometerBaseKm, 'km')}'),
                  Text('${s.operationsDeviceDistanceBase}: ${number(log.oldDeviceDistanceBaseKm, 'km')} → ${number(log.newDeviceDistanceBaseKm, 'km')}'),
                ]))),
          ],
        ]))));
  }
}
