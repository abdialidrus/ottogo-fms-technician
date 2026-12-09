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
import '../../../presentation/assignment_history_view.dart';
import '../data/demo_vehicle_operations.dart';
import '../../meter_calibration/domain/meter_intent.dart';
import 'cubit/demo_vehicle_operations_cubit.dart';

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

  String _meterLabel(AppLocalizations s, MeterKind kind) =>
      kind == MeterKind.hourMeter ? s.demoHourmeter : s.demoOdometer;

  String _value(BuildContext context, double? value, String unit) => value == null ? '—'
    : '${measurementLabel(value, Localizations.localeOf(context).languageCode)} $unit';

  Future<void> _recordAssignment(BuildContext context, Vehicle vehicle,
      AssignmentKind kind) async {
    final s = AppLocalizations.of(context);
    final cubit = context.read<DemoVehicleOperationsCubit>();
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: Text(_assignmentLabel(s, kind)), content: Text(s.demoIntentConfirm),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.demoRecordIntent)),
        ]));
    if (!context.mounted || confirmed != true || cubit.isClosed) return;
    await cubit.recordAssignment(vehicle, kind);
  }

  Future<void> _recordMeter(BuildContext context, Vehicle vehicle, MeterKind kind) async {
    final cubit = context.read<DemoVehicleOperationsCubit>();
    final value = await showDialog<double>(context: context,
      builder: (_) => _MeterDialog(kind: kind, label: _meterLabel(AppLocalizations.of(context), kind)));
    if (!context.mounted || value == null || cubit.isClosed) return;
    await cubit.recordMeter(vehicle, kind, value);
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
    return Scaffold(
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
          ListTile(title: Text(s.demoProposedDevice),
            subtitle: const Text(DemoVehicleOperations.proposedDeviceLabel)),
          for (final kind in (assigned
            ? [AssignmentKind.detach, AssignmentKind.replace, AssignmentKind.syncOdometer]
            : [AssignmentKind.attach]))
            OutlinedButton(onPressed: enabled ? () => _recordAssignment(context, vehicle, kind) : null,
              child: Text(_assignmentLabel(s, kind))),
          OutlinedButton.icon(icon: const Icon(Icons.history),
            onPressed: state.busy ? null : () {
              final history = cubit.catalog.history(vehicle);
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
                Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(s.demoAssignmentHistory))),
                  body: SafeArea(child: Column(children: [
                    Padding(padding: const EdgeInsets.all(12), child: Text(s.demoHistoryNotice)),
                    Expanded(child: AssignmentHistoryView(history: history)),
                  ])))));
            }, label: Text(s.demoAssignmentHistory)),
          const SizedBox(height: 16),
          if (state.busy) const LinearProgressIndicator(),
          if (state.failed) Text(s.demoIntentFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (full) Text(s.demoNotesLimit),
          Text(s.demoLocalNotes, style: Theme.of(context).textTheme.titleLarge),
          Text(s.demoNotesNotice),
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
                DemoAssignmentNote(:final review) => review == AssignmentReview.reviewRequired
                  ? s.demoReviewRequired : s.demoIntentFailed,
                DemoMeterNote(:final review) => review == MeterIntentReview.reviewRequired
                  ? s.demoReviewRequired : s.demoIntentFailed,
              }),
            ]),
          )),
        ],
      ))),
    );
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
