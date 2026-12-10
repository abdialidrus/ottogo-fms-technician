import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/device_assignment.dart';
import '../../../domain/vehicle.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/field_labels.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../../../presentation/demo_temporary_exit_guard.dart';
import 'cubit/vehicle_operations_history_cubit.dart';
import 'vehicle_operations_history_page.dart';
import '../data/demo_vehicle_operations.dart';
import '../../meter_calibration/domain/meter_intent.dart';
import 'cubit/demo_vehicle_operations_cubit.dart';
import 'demo_meter_update_dialog.dart';

final class DemoVehicleOperationsPage extends StatelessWidget {
  const DemoVehicleOperationsPage({super.key, required this.catalog,
    this.initialVehicleId, this.fuelBuilder});
  final DemoVehicleOperations catalog;
  final String? initialVehicleId;
  final Widget Function(BuildContext, Vehicle)? fuelBuilder;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => DemoVehicleOperationsCubit(catalog, initialVehicleId: initialVehicleId),
    child: _VehicleOperationsBody(fuelBuilder: fuelBuilder, pinned: initialVehicleId != null),
  );
}

class _VehicleOperationsBody extends StatelessWidget {
  const _VehicleOperationsBody({required this.fuelBuilder, required this.pinned});
  final Widget Function(BuildContext, Vehicle)? fuelBuilder;
  final bool pinned;

  String _assignmentLabel(AppLocalizations s, AssignmentKind kind) => switch (kind) {
    AssignmentKind.attach => s.demoAttach,
    AssignmentKind.detach => s.demoDetach,
    AssignmentKind.replace => s.demoReplace,
    AssignmentKind.syncOdometer => s.demoSyncOdometer,
  };

  String _meterReviewLabel(AppLocalizations s, MeterIntentReview review) => switch (review) {
    MeterIntentReview.reviewRequired => s.demoReviewRequired,
    MeterIntentReview.changedAssignment => s.operationsAssignmentChanged,
    MeterIntentReview.changedBaseline => s.operationsMeterChanged,
    MeterIntentReview.inactiveVehicle => s.operationsInactive,
    MeterIntentReview.scopeMismatch => s.operationsScopeChanged,
  };

  String _meterLabel(AppLocalizations s, MeterKind kind) =>
      kind == MeterKind.hourMeter ? s.demoHourmeter : s.demoOdometer;

  String _value(BuildContext context, double? value, String unit) => value == null ? '—'
    : '${measurementLabel(value, Localizations.localeOf(context).languageCode)} $unit';

  Future<void> _recordAssignment(BuildContext context, Vehicle vehicle,
      AssignmentKind kind) async {
    final s = AppLocalizations.of(context);
    final cubit = context.read<DemoVehicleOperationsCubit>();
    final needsDevice = kind == AssignmentKind.attach || kind == AssignmentKind.replace;
    if (needsDevice) {
      final proposed = await showDialog<String>(context: context, builder: (context) =>
        SimpleDialog(title: Text(s.demoChooseGps), children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(s.demoIntentConfirm)),
          for (final id in DemoVehicleOperations.proposalIds)
            SimpleDialogOption(onPressed: () => Navigator.pop(context, id),
              child: Text(cubit.catalog.deviceLabel(id))),
          SimpleDialogOption(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        ]));
      if (!context.mounted || proposed == null || cubit.isClosed) return;
      await cubit.recordAssignment(vehicle, kind, proposedId: proposed);
    } else {
      final confirmed = await showDialog<bool>(context: context, builder: (context) =>
        AlertDialog(title: Text(_assignmentLabel(s, kind)), content: Text(s.demoIntentConfirm),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.demoRecordIntent)),
          ]));
      if (!context.mounted || confirmed != true || cubit.isClosed) return;
      await cubit.recordAssignment(vehicle, kind);
    }
  }

  Future<void> _recordMeter(BuildContext context, Vehicle vehicle, MeterKind kind) async {
    final cubit = context.read<DemoVehicleOperationsCubit>();
    final value = await showDialog<double>(context: context,
      builder: (_) => _MeterDialog(kind: kind, label: _meterLabel(AppLocalizations.of(context), kind)));
    if (!context.mounted || value == null || cubit.isClosed) return;
    await cubit.recordMeter(vehicle, kind, value);
  }

  Future<void> _recordUpdate(BuildContext context, Vehicle vehicle) async {
    final cubit = context.read<DemoVehicleOperationsCubit>();
    final proposal = await showDialog<MeterUpdateRequest>(context: context,
      builder: (_) => DemoMeterUpdateDialog(vehicle: vehicle));
    if (!context.mounted || proposal == null || cubit.isClosed) return;
    await cubit.recordMeterUpdate(vehicle, proposal);
  }

  Future<void> _openHistory(BuildContext context, Vehicle vehicle,
      OperationsHistoryKind kind) async {
    final cubit = context.read<DemoVehicleOperationsCubit>();
    if (cubit.state.busy || !identical(cubit.state.selected, vehicle) ||
        ModalRoute.of(context)?.isCurrent != true) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      VehicleOperationsHistoryPage(source: cubit.source, vehicle: vehicle, kind: kind)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<DemoVehicleOperationsCubit>();
    final state = cubit.state;
    final vehicle = state.selected;
    final assigned = vehicle.device != null;
    final full = state.notes.length >= DemoVehicleOperationsCubit.maxNotes;
    final enabled = !state.busy && !full;
    final notes = state.notes.where((note) => note.vehicleId == vehicle.id).toList().reversed;
    return DemoTemporaryExitGuard(
      hasChanges: state.notes.isNotEmpty,
      busy: state.busy,
      notice: s.demoVehicleNotesExitNotice,
      child: Scaffold(
      appBar: AppBar(title: Text(s.demoPageTitle(s.demoVehicleTools))),
      body: SafeArea(child: AdaptiveContent(child: ListView(
        padding: const EdgeInsets.all(16), children: [
          AppMessage(message: s.demoVehicleToolsNotice,
            tone: AppTone.info, icon: Icons.science_outlined),
          const SizedBox(height: 16),
          InputDecorator(
            decoration: InputDecoration(labelText: s.vehicleDetail, border: const OutlineInputBorder()),
            child: DropdownButtonHideUnderline(child: DropdownButton<String>(
              isExpanded: true, value: vehicle.id,
              onChanged: state.busy || pinned ? null : (id) { if (id != null) cubit.select(id); },
              items: [for (final v in cubit.catalog.vehicles)
                DropdownMenuItem(value: v.id, child: Text(v.plateNumber ?? v.id))],
            )),
          ),
          const SizedBox(height: 16),
          Text(s.meterHeading, style: Theme.of(context).textTheme.titleLarge),
          AdaptiveCards(children: [
            Card(child: ListTile(title: Text(s.demoHourmeter),
              subtitle: Text(_value(context, vehicle.meter.hourMeter, 'h')),
              trailing: const Icon(Icons.edit_outlined),
              onTap: enabled ? () => _recordMeter(context, vehicle, MeterKind.hourMeter) : null)),
            Card(child: ListTile(title: Text(s.demoOdometer),
              subtitle: Text(_value(context, vehicle.meter.currentOdometerKm, 'km')),
              trailing: const Icon(Icons.edit_outlined),
              onTap: enabled ? () => _recordMeter(context, vehicle, MeterKind.odometer) : null)),
          ]),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: enabled ? () => _recordUpdate(context, vehicle) : null,
            icon: const Icon(Icons.edit_note), label: Text(s.demoMeterUpdate)),
          OutlinedButton.icon(onPressed: state.busy ? null : () => _openHistory(context, vehicle, OperationsHistoryKind.meter),
            icon: const Icon(Icons.history), label: Text(s.demoAdjustmentHistory)),
          if (fuelBuilder != null) ...[
            Card(child: ListTile(leading: const Icon(Icons.local_gas_station_outlined),
              title: Text(s.fuelHeading), subtitle: Text(vehicle.plateNumber ?? vehicle.id),
              trailing: const Icon(Icons.chevron_right),
              onTap: state.busy ? null : () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (context) => fuelBuilder!(context, vehicle))))),
            const SizedBox(height: 16),
          ],
          Text(s.demoAssignmentHeading, style: Theme.of(context).textTheme.titleLarge),
          Card(child: ListTile(leading: const Icon(Icons.sensors),
            title: Text(s.demoObservedDevice),
            subtitle: Text(assigned ? cubit.catalog.deviceLabel(vehicle.device!.id) : s.demoObservedAbsent))),
          Text(s.demoChooseGpsNotice),
          for (final kind in (assigned
            ? [AssignmentKind.detach, AssignmentKind.replace, AssignmentKind.syncOdometer]
            : [AssignmentKind.attach]))
            OutlinedButton(onPressed: enabled ? () => _recordAssignment(context, vehicle, kind) : null,
              child: Text(_assignmentLabel(s, kind))),
          OutlinedButton.icon(icon: const Icon(Icons.history),
            onPressed: state.busy ? null : () => _openHistory(context, vehicle,
              OperationsHistoryKind.assignment), label: Text(s.demoAssignmentHistory)),
          const SizedBox(height: 16),
          if (state.busy) const LinearProgressIndicator(),
          if (state.failed) Text(s.demoIntentFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (full) Text(s.demoNotesLimit),
          Text(s.demoLocalNotes, style: Theme.of(context).textTheme.titleLarge),
          Text(s.demoNotesNotice),
          if (state.notes.isNotEmpty) AppMessage(
            message: s.demoVehicleNotesExitNotice,
            tone: AppTone.warning, icon: Icons.info_outline),
          OutlinedButton.icon(onPressed: state.busy || notes.isEmpty ? null : () => cubit.reviewNotes(vehicle),
            icon: const Icon(Icons.fact_check_outlined), label: Text(s.operationsReviewNotes)),
          if (state.reviewedAt case final reviewed?)
            Text('${s.operationsReviewedAt}: ${AppFormats.dateTime(reviewed.toUtc(), Localizations.localeOf(context))} UTC'),
          if (state.observedAt case final observed?)
            Text('${s.operationsObservationAt}: ${AppFormats.dateTime(observed.toUtc(), Localizations.localeOf(context))} UTC'),
          Text(s.operationsReviewNotice),
          if (notes.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(s.demoNotesEmpty)),
          for (final note in notes) Card(child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              switch (note) {
                DemoAssignmentNote(:final intent) => Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_assignmentLabel(s, intent.kind), style: Theme.of(context).textTheme.titleMedium),
                    Text('${s.demoObservedDevice}: ${cubit.catalog.deviceLabel(intent.expectedDeviceId)}'),
                    if (intent.newDeviceId != null)
                      Text('${s.demoProposedDevice}: ${cubit.catalog.deviceLabel(intent.newDeviceId)}'),
                    Text(AppFormats.dateTime(intent.recordedAt.toLocal(), Localizations.localeOf(context))),
                  ]),
                DemoMeterUpdateNote(:final intent) => Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.demoMeterUpdate, style: Theme.of(context).textTheme.titleMedium),
                    Text('${s.demoHourmeter}: ${_value(context, intent.baseline.hourMeter, 'h')} → ${_value(context, intent.proposal.hourMeter, 'h')}'),
                    Text('${s.demoOdometerBase}: ${_value(context, intent.baseline.odometerBaseKm, 'km')} → ${_value(context, intent.proposal.odometerBaseKm, 'km')}'),
                    Text('${s.demoHourmeterBase}: ${_value(context, intent.baseline.hourMeterBase, 'h')} → ${_value(context, intent.proposal.hourMeterBase, 'h')}'),
                    Text('${s.demoOdometer}: ${_value(context, intent.baseline.currentOdometerKm, 'km')} → ${_value(context, intent.proposal.currentOdometerKm, 'km')}'),
                    Text('${s.demoOdometerSource}: ${intent.baseline.odometerSource ?? '—'} → ${intent.proposal.odometerSource}'),
                    Text(AppFormats.dateTime(intent.recordedAt.toLocal(), Localizations.localeOf(context))),
                  ]),
                DemoMeterNote(:final intent) => Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_meterLabel(s, intent.observation.kind), style: Theme.of(context).textTheme.titleMedium),
                    Text('${s.demoBaseline}: ${_value(context, intent.observation.previousValue, intent.observation.kind == MeterKind.hourMeter ? 'h' : 'km')}'),
                    Text('${s.demoMeasurement}: ${_value(context, intent.observation.value, intent.observation.kind == MeterKind.hourMeter ? 'h' : 'km')}'),
                    Text('${s.demoDifference}: ${_value(context, intent.observation.difference, intent.observation.kind == MeterKind.hourMeter ? 'h' : 'km')}'),
                    Text(AppFormats.dateTime(intent.observation.measuredAt.toLocal(), Localizations.localeOf(context))),
                  ]),
              },
              const SizedBox(height: 6),
              Text(s.demoIntentBlocked),
              Text(switch (note) {
                DemoAssignmentNote(:final review) => switch (review) {
                  AssignmentReview.reviewRequired => s.demoReviewRequired,
                  AssignmentReview.changedAssignment => s.operationsAssignmentChanged,
                  AssignmentReview.inactiveVehicle => s.operationsInactive,
                  AssignmentReview.scopeMismatch => s.operationsScopeChanged,
                },
                DemoMeterUpdateNote(:final review) => _meterReviewLabel(s, review),
                DemoMeterNote(:final review) => _meterReviewLabel(s, review),
              }),
            ]),
          )),
        ],
      ))),
    ));
  }
}

class _MeterDialog extends StatefulWidget {
  const _MeterDialog({required this.kind, required this.label});
  final MeterKind kind;
  final String label;
  @override
  State<_MeterDialog> createState() => _MeterDialogState();
}
class _MeterDialogState extends State<_MeterDialog> {
  final _controller = TextEditingController();
  final _form = GlobalKey<FormState>();
  double? _parse(String? raw) {
    final value = double.tryParse((raw ?? '').trim().replaceAll(',', '.'));
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.label),
      content: Form(key: _form, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Text(s.demoIntentConfirm),
          const SizedBox(height: 12),
          TextFormField(controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: s.demoMeasurement,
              suffixText: widget.kind == MeterKind.hourMeter ? 'h' : 'km'),
            validator: (raw) => _parse(raw) == null ? s.fuelInvalidNumber : null),
        ],
      ))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(onPressed: () {
          if (_form.currentState!.validate()) Navigator.pop(context, _parse(_controller.text));
        }, child: Text(s.demoRecordIntent)),
      ],
    );
  }
}
