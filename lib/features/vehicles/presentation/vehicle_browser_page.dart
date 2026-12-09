import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_empty_state.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../core/domain/failure/failure.dart';
import '../../../domain/vehicle.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/field_labels.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../domain/vehicle_browser_source.dart';
import 'cubit/vehicle_browser_cubit.dart';

/// This route is wired only to the explicit demo source today.
final class VehicleBrowserPage extends StatelessWidget {
  const VehicleBrowserPage({required this.source, this.actionsBuilder, super.key});
  final VehicleBrowserSource source;
  final Widget Function(BuildContext, Vehicle)? actionsBuilder;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = VehicleBrowserCubit(source);
      unawaited(cubit.refresh());
      return cubit;
    },
    child: _VehicleBrowserBody(actionsBuilder: actionsBuilder),
  );
}

enum _Filter { all, active, inactive, observedGps, noGps }

class _VehicleBrowserBody extends StatefulWidget {
  const _VehicleBrowserBody({this.actionsBuilder});
  final Widget Function(BuildContext, Vehicle)? actionsBuilder;
  @override
  State<_VehicleBrowserBody> createState() => _VehicleBrowserBodyState();
}

class _VehicleBrowserBodyState extends State<_VehicleBrowserBody> {
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;
  bool _opening = false;
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _open(Vehicle vehicle) async {
    if (_opening) return;
    final cubit = context.read<VehicleBrowserCubit>();
    _opening = true;
    try {
      await cubit.open(vehicle);
      if (!mounted || !cubit.visible || cubit.state.selected?.id != vehicle.id ||
          ModalRoute.of(context)?.isCurrent != true) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
        BlocProvider.value(value: cubit, child: _VehicleDetail(actionsBuilder: widget.actionsBuilder))));
    } finally {
      if (!cubit.isClosed) cubit.clearDetail();
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<VehicleBrowserCubit>();
    final state = cubit.state;
    final snapshot = cubit.visible ? state.snapshot : null;
    final query = _search.text.trim().toLowerCase();
    String filterLabel(_Filter filter) => switch (filter) {
      _Filter.all => s.masterAll,
      _Filter.active => s.assignmentHistoryActive,
      _Filter.inactive => s.assignmentHistoryInactive,
      _Filter.observedGps => s.vehicleObservedGps,
      _Filter.noGps => s.vehicleNoObservedGps,
    };
    final rows = (snapshot?.vehicles ?? const <Vehicle>[]).where((vehicle) {
      final matches = query.isEmpty || [vehicle.plateNumber, vehicle.name,
        vehicle.id, vehicle.model?.model, vehicle.type?.name]
        .whereType<String>().any((value) => value.toLowerCase().contains(query));
      return matches && (switch (_filter) {
        _Filter.all => true,
        _Filter.active => vehicle.active,
        _Filter.inactive => !vehicle.active,
        _Filter.observedGps => vehicle.device != null,
        _Filter.noGps => vehicle.device == null,
      });
    }).toList()..sort((a, b) {
      final order = (a.plateNumber ?? a.id).compareTo(b.plateNumber ?? b.id);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    final failure = state.failure;
    return Scaffold(
      appBar: AppBar(title: Text(s.demoPageTitle(s.vehicleBrowse)),
        actions: [IconButton(tooltip: s.refresh, onPressed: state.busy || !cubit.visible
          ? null : cubit.refresh, icon: const Icon(Icons.refresh))]),
      body: SafeArea(child: AdaptiveContent(child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppMessage(message: s.vehicleBrowseNotice, tone: AppTone.info, icon: Icons.science_outlined),
            if (!cubit.visible)
              Text(s.workspaceAccessBlocked)
            else ...[
              if (snapshot != null) Text(s.updatedUtc(AppFormats.dateTime(snapshot.downloadedAt.toUtc(),
                Localizations.localeOf(context)))),
              const SizedBox(height: 12),
              TextField(controller: _search, enabled: !state.busy,
                onChanged: (_) { cubit.clearLookup(); setState(() {}); },
                decoration: InputDecoration(labelText: s.vehicleBrowseSearch,
                  prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(tooltip: s.clearSearch,
                    onPressed: state.busy ? null : () { _search.clear(); cubit.clearLookup(); setState(() {}); },
                    icon: const Icon(Icons.clear)))),
              OutlinedButton.icon(onPressed: state.busy || snapshot == null || query.isEmpty
                ? null : () => cubit.lookupPlate(_search.text),
                icon: const Icon(Icons.manage_search), label: Text(s.vehicleExactLookup)),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final filter in _Filter.values)
                  ChoiceChip(label: Text(filterLabel(filter)), selected: filter == _filter,
                    onSelected: state.busy ? null : (_) => setState(() => _filter = filter)),
              ]),
              if (state.busy) const LinearProgressIndicator(),
              if (failure != null) AppMessage(message: switch (failure) {
                NotFoundFailure() => s.vehicleLookupMissing,
                ConflictFailure() => s.vehicleLookupAmbiguous,
                _ => s.vehicleReadFailed,
              }, tone: AppTone.warning, icon: Icons.warning_amber, announce: true),
              if (state.lookup case final found?) ...[
                AppSectionHeader(title: s.vehicleLookupResult),
                _VehicleTile(vehicle: found, onTap: state.busy ? null : () => _open(found)),
              ],
              AppSectionHeader(title: s.inventoryVehicleHeading,
                supportingText: AppFormats.count(rows.length, Localizations.localeOf(context))),
            ],
          ]))),
        if (cubit.visible && !state.busy && rows.isEmpty)
          SliverToBoxAdapter(child: AppEmptyState(title: s.inventoryEmpty,
            message: s.vehicleBrowseSearch, icon: Icons.search_off)),
        SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(itemCount: rows.length, itemBuilder: (_, index) =>
            _VehicleTile(vehicle: rows[index], onTap: state.busy ? null : () => _open(rows[index])))),
      ]))),
    );
  }
}

class _VehicleTile extends StatelessWidget {
  const _VehicleTile({required this.vehicle, this.onTap});
  final Vehicle vehicle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Card(child: ListTile(leading: const Icon(Icons.local_shipping_outlined),
      title: Text(vehicle.plateNumber ?? vehicle.id),
      subtitle: Text([if (vehicle.model case final model?) '${model.brand} ${model.model}',
        vehicle.active ? s.assignmentHistoryActive : s.assignmentHistoryInactive,
        vehicle.device == null ? s.vehicleNoObservedGps : s.vehicleObservedGps].join(' · ')),
      trailing: const Icon(Icons.chevron_right), onTap: onTap));
  }
}

class _VehicleDetail extends StatelessWidget {
  const _VehicleDetail({this.actionsBuilder});
  final Widget Function(BuildContext, Vehicle)? actionsBuilder;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<VehicleBrowserCubit>();
    final vehicle = cubit.visible ? cubit.state.selected : null;
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(s.vehicleDetail))),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: vehicle == null ? Center(child: Text(s.workspaceAccessBlocked))
          : ListView(padding: const EdgeInsets.all(16), children: [
            Text(vehicle.plateNumber ?? vehicle.id, style: Theme.of(context).textTheme.headlineSmall),
            Text(s.vehicleBrowseNotice),
            const SizedBox(height: 12),
            VehicleReadSummary(vehicle: vehicle),
            if (actionsBuilder != null) actionsBuilder!(context, vehicle),
          ]))));
  }
}

/// Reusable read-only summary. No command/configuration fields or mutation.
final class VehicleReadSummary extends StatelessWidget {
  const VehicleReadSummary({required this.vehicle, super.key});
  final Vehicle vehicle;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final meter = vehicle.meter;
    String number(double? value, String unit) =>
      value == null ? '—' : '${measurementLabel(value, language)} $unit';
    Widget field(String label, String? value) => ListTile(
      title: Text(label), subtitle: Text(value == null || value.isEmpty ? '—' : value));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppSectionHeader(title: s.vehicleIdentity),
      Card(child: Column(children: [
        field(s.masterRecordId, vehicle.id),
        field(s.vehicleName, vehicle.name),
        field(s.masterStatus, vehicle.active ? s.assignmentHistoryActive : s.assignmentHistoryInactive),
        field(s.workspaceOrganization, vehicle.organization?.name ?? vehicle.organizationId),
        field(s.workspaceGroup, vehicle.groupIds.join(', ')),
        field(s.masterVehicleModels, vehicle.model == null ? null : '${vehicle.model!.brand} ${vehicle.model!.model}'),
        field(s.masterVehicleTypes, vehicle.type?.name),
        field(s.masterReferenceCapacity, number(vehicle.model?.tankCapacityL, 'L')),
        field(s.vehicleVin, vehicle.vin),
        field(s.workPlacement, vehicle.gpsPlacement),
      ])),
      AppSectionHeader(title: s.demoAssignmentHeading),
      Card(child: Column(children: [
        field(s.vehicleObservedGps, vehicle.device == null ? s.vehicleNoObservedGps
          : vehicle.device!.externalId ?? vehicle.device!.id),
        if (vehicle.device case final device?) ...[
          field(s.vehicleGpsModel, device.model),
          field(s.assignmentHistoryProtocol, device.protocol),
          field(s.assignmentHistoryMasterStatus, device.active ? s.assignmentHistoryActive : s.assignmentHistoryInactive),
        ],
      ])),
      Text(s.vehicleObservationNotice),
      const SizedBox(height: 12),
      AppSectionHeader(title: s.meterHeading),
      Card(child: Column(children: [
        field(s.demoHourmeter, number(meter.hourMeter, 'h')),
        field(s.demoOdometer, number(meter.currentOdometerKm, 'km')),
        field(s.demoOdometerBase, number(meter.odometerBaseKm, 'km')),
        field(s.demoHourmeterBase, number(meter.hourMeterBase, 'h')),
        field(s.demoOdometerSource, meter.odometerSource),
      ])),
      Text(s.masterCapacityNotice),
    ]);
  }
}
