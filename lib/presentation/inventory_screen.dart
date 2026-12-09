import '../l10n/generated/app_localizations.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/components/app_loading_state.dart';
import '../core/design_system/components/app_error_state.dart';
import '../core/design_system/components/app_empty_state.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../domain/inventory.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';
import '../features/inventory/presentation/cubit/inventory_cubit.dart';
import 'adaptive_layout.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key, required this.kind, this.picking = false,
    this.vehicleActionsBuilder, this.onStartWork, this.onBrowseFleet, this.onBrowseGps});
  final VoidCallback? onBrowseGps;
  final VoidCallback? onBrowseFleet;
  final Widget? Function(BuildContext, InventoryEntry)? vehicleActionsBuilder;
  final Future<void> Function(InventoryEntry, WorkKind)? onStartWork;
  final InventoryKind kind;
  final bool picking;
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final vehicle = widget.kind == InventoryKind.vehicle;
    final cubit = context.watch<InventoryCubit>();
    final state = cubit.state;
    final search = _search.text.trim().toUpperCase();
    final entries = state.entries.where((entry) => entry.kind == widget.kind &&
      (search.isEmpty || entry.identifier.toUpperCase().contains(search) ||
        entry.site.toUpperCase().contains(search) || entry.label.toUpperCase().contains(search)))
      .toList(growable: false);
    return AdaptiveContent(child: CustomScrollView(slivers: [
      SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(strings.inventoryNotice),
          if (!vehicle && !widget.picking && widget.onBrowseGps != null)
            OutlinedButton.icon(onPressed: widget.onBrowseGps,
              icon: const Icon(Icons.sensors), label: Text(strings.gpsBrowse)),
          if (vehicle && !widget.picking && widget.onBrowseFleet != null)
            OutlinedButton.icon(onPressed: widget.onBrowseFleet,
              icon: const Icon(Icons.local_shipping_outlined), label: Text(strings.vehicleBrowse)),
          const SizedBox(height: 12),
          TextField(controller: _search, onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: vehicle ? strings.inventorySearchVehicle : strings.inventorySearchGps,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(tooltip: strings.clearSearch, icon: const Icon(Icons.clear),
                onPressed: () { _search.clear(); setState(() {}); }))),
          const SizedBox(height: 8),
          AppSectionHeader(title: vehicle ? strings.inventoryVehicleHeading : strings.inventoryGpsHeading,
            trailing: IconButton(onPressed: state.busy ? null : cubit.refresh,
              tooltip: strings.refresh, icon: const Icon(Icons.refresh))),
          if (state.loaded && state.failure != null) AppMessage(message: strings.inventoryFailure,
            tone: AppTone.warning, icon: Icons.warning_amber, announce: true),
          if (state.loaded && state.failure != null) Text(strings.inventoryRefreshBeforePick),
          if (state.busy) const LinearProgressIndicator(),
        ]))),
      if (!state.loaded || entries.isEmpty)
        SliverToBoxAdapter(child: !state.loaded
          ? state.busy ? AppLoadingState(label: strings.loadingLocal)
            : AppErrorState(title: strings.inventoryUnavailable, message: strings.inventoryFailure,
                retryLabel: strings.retry, onRetry: cubit.refresh)
          : AppEmptyState(title: strings.inventoryEmpty, message: strings.inventorySearchHint,
              icon: Icons.search_off))
      else SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(itemCount: entries.length, itemBuilder: (_, i) {
          final entry = entries[i];
          return Card(child: ListTile(
            title: Text(entry.identifier), subtitle: Text('${entry.site} · ${entry.label}'),
            trailing: Icon(widget.picking ? Icons.check : Icons.chevron_right),
            onTap: state.busy || (widget.picking && !state.canSelect) ? null : () {
              if (widget.picking) {
                if (cubit.isClosed || !identical(cubit.state, state) || !cubit.state.canSelect ||
                    ModalRoute.of(context)?.isCurrent != true) return;
                Navigator.of(context).pop(entry);
              }
              else {
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _InventoryDemoDetail(entry: entry,
                  vehicleActionsBuilder: widget.vehicleActionsBuilder, onStartWork: widget.onStartWork)));
              }
            },
          ));
        })),
    ]));
  }
}

class _InventoryDemoDetail extends StatelessWidget {
  const _InventoryDemoDetail({required this.entry, this.vehicleActionsBuilder, this.onStartWork});
  final InventoryEntry entry;
  final Widget? Function(BuildContext, InventoryEntry)? vehicleActionsBuilder;
  final Future<void> Function(InventoryEntry, WorkKind)? onStartWork;
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final current = context.watch<InventoryCubit>().state;
    final selectable = current.canSelect && current.entries.any((e) =>
      e.id == entry.id && e.kind == entry.kind && e.identifier == entry.identifier && e.site == entry.site);
    final actions = selectable ? vehicleActionsBuilder?.call(context, entry) : null;
    return Scaffold(
    appBar: AppBar(title: Text(entry.kind == InventoryKind.vehicle ? strings.vehicleDetail : strings.gpsDetail)),
    body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
      child: ListView(padding: const EdgeInsets.all(16), children: [
      Text(strings.inventoryDetailNotice),
      ListTile(title: Text(entry.kind == InventoryKind.vehicle ? strings.vehicleIdentity : strings.sampleExternalId), subtitle: Text(entry.identifier)),
      ListTile(title: Text(strings.sampleSite), subtitle: Text(entry.site)),
      ListTile(title: Text(strings.description), subtitle: Text(entry.label)),
      if (entry.kind == InventoryKind.vehicle) ...[
        if (actions != null) actions else
          Card(child: ListTile(title: Text(strings.meterHeading),
            subtitle: Text(strings.meterUnavailable))),
      ] else ...[
        if (actions != null) actions else
          Card(child: ListTile(title: Text(strings.assignmentUnverified),
            subtitle: Text(strings.assignmentSampleNotice))),
      ],
      if (onStartWork != null) ...[
        const SizedBox(height: 16),
        AppSectionHeader(title: strings.startWork),
        for (final kind in WorkKind.values)
          OutlinedButton.icon(icon: Icon(kindIcon(kind)),
            label: Text(kindLabel(kind, strings: strings)),
            onPressed: selectable ? () => onStartWork!(entry, kind) : null),
      ],
    ]))),
    );
  }
}
