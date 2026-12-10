import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_empty_state.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../domain/vehicle.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/field_labels.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../domain/demo_fuel_draft_store.dart';
import '../domain/fuel_browser_source.dart';
import 'cubit/fuel_browser_cubit.dart';
import 'demo_fuel_page.dart';

/// Mounted only by the synthetic preview composition.
final class FuelBrowserPage extends StatelessWidget {
  const FuelBrowserPage({required this.source, required this.vehicle,
    this.demoStore, super.key});
  final DemoFuelDraftStore? demoStore;
  final FuelBrowserSource source;
  final Vehicle vehicle;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = FuelBrowserCubit(source, vehicle);
      unawaited(cubit.refresh());
      return cubit;
    },
    child: _BrowserBody(source: source, vehicle: vehicle, demoStore: demoStore),
  );
}

class _BrowserBody extends StatefulWidget {
  const _BrowserBody({required this.source, required this.vehicle, required this.demoStore});
  final DemoFuelDraftStore? demoStore;
  final FuelBrowserSource source;
  final Vehicle vehicle;
  @override
  State<_BrowserBody> createState() => _BrowserBodyState();
}

class _BrowserBodyState extends State<_BrowserBody> {
  bool _opening = false;
  bool _activeOnly = false;
  Future<void> _open(FuelCalibration expected) async {
    final cubit = context.read<FuelBrowserCubit>();
    if (_opening) return;
    _opening = true;
    try {
      await cubit.open(expected);
      final snapshot = cubit.state.selected;
      if (!mounted || !cubit.visible || snapshot == null ||
          snapshot.calibration.id != expected.id ||
          ModalRoute.of(context)?.isCurrent != true) return;
      FuelCalibrationDraft? initial;
      final store = widget.demoStore;
      if (store != null) {
        final loaded = await store.read(snapshot);
        if (!mounted || !cubit.visible || !identical(cubit.state.selected, snapshot) ||
            ModalRoute.of(context)?.isCurrent != true) return;
        if (loaded is! Ok<FuelCalibrationDraft>) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context).demoFuelDraftLoadFailed)));
          return;
        }
        initial = loaded.value;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
        DemoFuelPage(snapshot: snapshot, initialDraft: initial, demoStore: store,
          referenceCapacityL: widget.vehicle.model?.tankCapacityL,
          load: ReadFuelBrowserSnapshot(widget.source),
          isScopeCurrent: () => cubit.visible &&
            identical(cubit.state.selected, snapshot))));
    } finally {
      if (!cubit.isClosed) cubit.clearDetail();
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<FuelBrowserCubit>();
    final state = cubit.state;
    final locale = Localizations.localeOf(context);
    final records = cubit.visible ? state.items.where((item) =>
      !_activeOnly || item.active && item.vehicle.active).toList() : <FuelCalibration>[];
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(s.fuelCalibrationList)),
      actions: [IconButton(tooltip: s.refresh, icon: const Icon(Icons.refresh),
        onPressed: !cubit.visible || state.busy ? null : cubit.refresh)]),
      body: SafeArea(child: AdaptiveContent(child: ListView(
        padding: const EdgeInsets.all(16), children: [
          Text(widget.vehicle.plateNumber ?? widget.vehicle.id,
            style: Theme.of(context).textTheme.headlineSmall),
          AppMessage(message: s.fuelBrowserNotice, tone: AppTone.info,
            icon: Icons.science_outlined),
          if (!cubit.visible) Text(s.fuelAccessDenied) else ...[
            FilterChip(label: Text(s.fuelActiveOnly), selected: _activeOnly,
              onSelected: state.busy ? null : (value) => setState(() => _activeOnly = value)),
            if (state.busy) const LinearProgressIndicator(),
            if (state.failure != null) AppMessage(
              message: state.failure is ConflictFailure ? s.fuelMasterChanged : s.fuelReadListFailed,
              tone: AppTone.warning, icon: Icons.warning_amber),
            if (state.loaded && records.isEmpty)
              AppEmptyState(title: s.fuelNoCalibrations, message: s.fuelBrowserNotice,
                icon: Icons.local_gas_station_outlined),
            for (final item in records)
              Card(child: ListTile(
                leading: const Icon(Icons.local_gas_station_outlined),
                title: Text(s.fuelCapacity(measurementLabel(item.tankCapacityL, locale.languageCode))),
                subtitle: Text([item.id,
                  item.active && item.vehicle.active ? s.assignmentHistoryActive : s.assignmentHistoryInactive,
                  s.fuelCreatedAt(AppFormats.dateTime(item.createdAt.toUtc(), locale)),
                ].join('\n')),
                trailing: const Icon(Icons.chevron_right),
                onTap: state.busy ? null : () => _open(item))),
          ],
        ]))));
  }
}
