import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_empty_state.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../domain/gps_device.dart';
import '../../../domain/vehicle.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../../../presentation/scanner_screen.dart';
import '../domain/gps_browser_source.dart';
import 'cubit/gps_browser_cubit.dart';

/// Only explicit demo composition mounts this page today.
final class GpsBrowserPage extends StatelessWidget {
  const GpsBrowserPage({required this.source, this.initialScan,
    this.vehicleBuilder, super.key});
  final GpsBrowserSource source;
  final String? initialScan;
  final Widget Function(BuildContext, Vehicle)? vehicleBuilder;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = GpsBrowserCubit(source);
      unawaited(cubit.refresh(initialScan: initialScan));
      return cubit;
    },
    child: _GpsBody(vehicleBuilder: vehicleBuilder),
  );
}

String _evidenceLabel(AppLocalizations s, DeviceAssignmentEvidence evidence) => switch (evidence) {
  DeviceAssignmentEvidence.observedAssigned => s.gpsObservedAssigned,
  DeviceAssignmentEvidence.observedUnassigned => s.gpsCandidateUnassigned,
  DeviceAssignmentEvidence.unknown => s.gpsAssignmentUnknown,
  DeviceAssignmentEvidence.conflict => s.gpsAssignmentConflict,
};

enum _Filter { all, active, inactive, candidate, assigned, unknown, conflict }

class _GpsBody extends StatefulWidget {
  const _GpsBody({this.vehicleBuilder});
  final Widget Function(BuildContext, Vehicle)? vehicleBuilder;
  @override
  State<_GpsBody> createState() => _GpsBodyState();
}

class _GpsBodyState extends State<_GpsBody> {
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;
  bool _opening = false, _scanning = false;
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _scan() async {
    final cubit = context.read<GpsBrowserCubit>();
    if (_scanning || _opening || !cubit.visible || cubit.state.busy) return;
    _scanning = true;
    try {
      final value = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ScannerScreen()));
      if (!mounted || value == null || !cubit.visible) return;
      _search.text = value;
      setState(() => _filter = _Filter.all);
      cubit.matchExternalId(value);
    } finally { _scanning = false; }
  }

  Future<void> _open(GpsDevice device) async {
    final cubit = context.read<GpsBrowserCubit>();
    if (_opening || _scanning) return;
    _opening = true;
    try {
      await cubit.open(device);
      if (!mounted || !cubit.visible || cubit.state.selected?.id != device.id ||
          ModalRoute.of(context)?.isCurrent != true) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
        BlocProvider.value(value: cubit, child: _GpsDetail(vehicleBuilder: widget.vehicleBuilder))));
    } finally {
      if (!cubit.isClosed) cubit.clearDetail();
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<GpsBrowserCubit>();
    final state = cubit.state;
    final snapshot = cubit.visible ? state.snapshot : null;
    final exact = state.exactId;
    final query = _search.text.trim().toLowerCase();
    final devices = snapshot?.candidate.devices ?? const <GpsDevice>[];
    final matches = exact == null ? devices : externalIdMatches(devices, exact);
    String filterLabel(_Filter filter) => switch (filter) {
      _Filter.all => s.masterAll,
      _Filter.active => s.assignmentHistoryActive,
      _Filter.inactive => s.assignmentHistoryInactive,
      _Filter.candidate => s.gpsCandidateUnassigned,
      _Filter.assigned => s.gpsObservedAssigned,
      _Filter.unknown => s.gpsAssignmentUnknown,
      _Filter.conflict => s.gpsAssignmentConflict,
    };
    final rows = matches.where((device) {
      if (exact != null) return true;
      if (query.isNotEmpty && ![device.externalId, device.id, device.summary.model,
          device.summary.protocol].whereType<String>().any((value) =>
            value.toLowerCase().contains(query))) return false;
      final evidence = snapshot!.evidence(device.id);
      return switch (_filter) {
        _Filter.all => true,
        _Filter.active => device.active,
        _Filter.inactive => !device.active,
        _Filter.candidate => evidence == DeviceAssignmentEvidence.observedUnassigned,
        _Filter.assigned => evidence == DeviceAssignmentEvidence.observedAssigned,
        _Filter.unknown => evidence == DeviceAssignmentEvidence.unknown,
        _Filter.conflict => evidence == DeviceAssignmentEvidence.conflict,
      };
    }).toList()..sort((a, b) {
      final order = (a.externalId ?? a.id).compareTo(b.externalId ?? b.id);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(s.gpsBrowse)),
      actions: [IconButton(tooltip: s.refresh, onPressed: state.busy || !cubit.visible
        ? null : () => cubit.refresh(), icon: const Icon(Icons.refresh))]),
      body: SafeArea(child: AdaptiveContent(child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppMessage(message: s.gpsBrowseNotice, tone: AppTone.info, icon: Icons.science_outlined),
            if (!cubit.visible) Text(s.workspaceAccessBlocked) else ...[
              if (snapshot != null) Text(s.updatedUtc(AppFormats.dateTime(
                snapshot.candidate.downloadedAt.toUtc(), Localizations.localeOf(context)))),
              const SizedBox(height: 12),
              TextField(controller: _search, enabled: !state.busy,
                onChanged: (_) { cubit.clearMatch(); setState(() {}); },
                decoration: InputDecoration(labelText: s.gpsBrowseSearch,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(tooltip: s.clearSearch,
                    onPressed: state.busy ? null : () {
                      _search.clear(); cubit.clearMatch(); setState(() {});
                    }, icon: const Icon(Icons.clear)))),
              OutlinedButton.icon(onPressed: state.busy || snapshot == null || query.isEmpty
                ? null : () => cubit.matchExternalId(_search.text),
                icon: const Icon(Icons.manage_search), label: Text(s.gpsExactLookup)),
              OutlinedButton.icon(onPressed: state.busy || snapshot == null ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner), label: Text(s.scanDevice)),
              if (exact != null) ...[
                Text('${s.gpsExactLookup}: $exact'),
                Text(rows.length > 1 ? s.gpsMultipleMatches
                  : rows.isEmpty ? s.scanNoMatch : s.gpsExplicitSelection),
                TextButton(onPressed: state.busy ? null : () {
                  _search.clear(); cubit.clearMatch(); setState(() => _filter = _Filter.all);
                }, child: Text(s.clearSearch)),
              ] else Wrap(spacing: 8, runSpacing: 8, children: [
                for (final filter in _Filter.values)
                  ChoiceChip(label: Text(filterLabel(filter)), selected: filter == _filter,
                    onSelected: state.busy ? null : (_) => setState(() => _filter = filter)),
              ]),
              if (state.busy) const LinearProgressIndicator(),
              if (state.failure != null) AppMessage(message: s.gpsReadFailed,
                tone: AppTone.warning, icon: Icons.warning_amber, announce: true),
              AppSectionHeader(title: s.inventoryGpsHeading,
                supportingText: AppFormats.count(rows.length, Localizations.localeOf(context))),
            ],
          ]))),
        if (snapshot != null && !state.busy && rows.isEmpty)
          SliverToBoxAdapter(child: AppEmptyState(title: s.inventoryEmpty,
            message: s.gpsBrowseSearch, icon: Icons.search_off)),
        SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(itemCount: rows.length, itemBuilder: (_, index) {
            final device = rows[index];
            return Card(child: ListTile(leading: const Icon(Icons.sensors),
              title: Text(device.externalId ?? device.id),
              subtitle: Text([device.summary.model ?? '—',
                device.active ? s.assignmentHistoryActive : s.assignmentHistoryInactive,
                _evidenceLabel(s, snapshot!.evidence(device.id))].join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: state.busy ? null : () => _open(device)));
          })),
      ]))));
  }
}

class _GpsDetail extends StatelessWidget {
  const _GpsDetail({this.vehicleBuilder});
  final Widget Function(BuildContext, Vehicle)? vehicleBuilder;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final cubit = context.watch<GpsBrowserCubit>();
    final snapshot = cubit.visible ? cubit.state.snapshot : null;
    final device = cubit.visible ? cubit.state.selected : null;
    Widget field(String label, String? value) => ListTile(title: Text(label),
      subtitle: Text(value == null || value.isEmpty ? '—' : value));
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(s.gpsDetail))),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: snapshot == null || device == null ? Center(child: Text(s.workspaceAccessBlocked))
          : ListView(padding: const EdgeInsets.all(16), children: [
            Text(device.externalId ?? device.id, style: Theme.of(context).textTheme.headlineSmall),
            Text(s.gpsBrowseNotice),
            Card(child: Column(children: [
              field(s.masterRecordId, device.id),
              field(s.sampleExternalId, device.externalId),
              field(s.vehicleGpsModel, device.summary.model),
              field(s.assignmentHistoryProtocol, device.summary.protocol),
              field(s.masterDataSources, device.summary.dataSourceId),
              field(s.assignmentHistoryMasterStatus, device.active
                ? s.assignmentHistoryActive : s.assignmentHistoryInactive),
              field(s.workspaceGroup, snapshot.candidate.scope.groupId),
            ])),
            AppSectionHeader(title: s.demoAssignmentHeading),
            Text(_evidenceLabel(s, snapshot.evidence(device.id))),
            Text(s.gpsCandidateNotice),
            for (final vehicle in snapshot.linkedVehicles(device.id))
              Card(child: ListTile(title: Text(vehicle.plateNumber ?? vehicle.id),
                subtitle: Text(s.gpsObservedAssigned),
                trailing: vehicleBuilder != null && snapshot.evidence(device.id) ==
                  DeviceAssignmentEvidence.observedAssigned ? const Icon(Icons.chevron_right) : null,
                onTap: vehicleBuilder == null || snapshot.evidence(device.id) !=
                  DeviceAssignmentEvidence.observedAssigned ? null : () {
                    if (!cubit.visible || !identical(cubit.state.selected, device)) return;
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (context) => vehicleBuilder!(context, vehicle)));
                  })),
          ]))));
  }
}
