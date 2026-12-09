import '../l10n/generated/app_localizations.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../core/domain/result/result.dart';
import '../domain/inventory.dart';
import '../domain/work_session.dart';
import '../features/inventory/presentation/cubit/inventory_cubit.dart';
import '../features/inventory/presentation/cubit/inventory_state.dart';
import '../features/scanner/domain/scan_resolution.dart';
import 'adaptive_layout.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';

class ScanSelection {
  const ScanSelection(this.kind, this.entry, {required this.snapshot});
  final WorkKind kind;
  final InventoryEntry? entry;
  final InventoryState snapshot;
}

class ScanResolutionScreen extends StatefulWidget {
  const ScanResolutionScreen({super.key, required this.identifier, this.gpsReviewBuilder});
  final Widget Function(BuildContext, String?)? gpsReviewBuilder;
  final String identifier;
  @override
  State<ScanResolutionScreen> createState() => _ScanResolutionScreenState();
}

class _ScanResolutionScreenState extends State<ScanResolutionScreen> {
  String? _chosenId;
  InventoryState? _chosenSnapshot;
  bool _manual = false;
  bool _returning = false;

  void _select(InventoryCubit cubit, InventoryState state,
      ScanResolution resolution, WorkKind kind) {
    if (!mounted || _returning || ModalRoute.of(context)?.isCurrent != true) return;
    if (!identical(cubit.state, state) || cubit.isClosed) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).scanInventoryChanged),
      ));
      return;
    }
    final chosen = chooseDemoScan(resolution, manual: _manual,
      chosenId: identical(_chosenSnapshot, state) ? _chosenId : null);
    if (chosen case Ok<InventoryEntry?>(:final value)) {
      _returning = true;
      Navigator.of(context).pop(ScanSelection(kind, value, snapshot: state));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final cubit = context.watch<InventoryCubit>();
    final state = cubit.state;
    final result = resolveDemoScan(raw: widget.identifier,
      entries: state.entries, canSelect: state.canSelect);
    if (result is! Ok<ScanResolution>) {
      return Scaffold(appBar: AppBar(title: Text(strings.identifyDevice)),
        body: SafeArea(child: Padding(padding: const EdgeInsets.all(16),
          child: Text(strings.scanInvalidReturn))));
    }
    final resolution = result.value;
    final chosenId = identical(_chosenSnapshot, state) ? _chosenId : null;
    final selected = chooseDemoScan(resolution, manual: _manual, chosenId: chosenId);
    final ready = selected is Ok<InventoryEntry?>;
    final chosen = selected is Ok<InventoryEntry?> ? selected.value : null;
    final message = switch (resolution.kind) {
      ScanMatchKind.unavailable => strings.scanUnavailable,
      ScanMatchKind.noMatch => strings.scanNoMatch,
      ScanMatchKind.unique => strings.scanUnique,
      ScanMatchKind.ambiguous => strings.scanAmbiguous,
      ScanMatchKind.inconsistent => strings.scanInconsistent,
    };
    return Scaffold(appBar: AppBar(title: Text(strings.identifyDevice)),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(resolution.identifier, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        AppMessage(message: message, tone: resolution.kind == ScanMatchKind.unique ? AppTone.info : AppTone.warning,
          icon: resolution.kind == ScanMatchKind.unique ? Icons.info_outline : Icons.warning_amber),
        Text(strings.scanLocalNotice),
        if (widget.gpsReviewBuilder != null)
          OutlinedButton.icon(onPressed: () {
            if (_returning || ModalRoute.of(context)?.isCurrent != true) return;
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) =>
              widget.gpsReviewBuilder!(context, resolution.identifier)));
          }, icon: const Icon(Icons.sensors), label: Text(strings.gpsReviewScan)),
        if (state.busy) const LinearProgressIndicator(),
        if ((!state.canSelect || resolution.kind == ScanMatchKind.inconsistent) && !state.busy)
          OutlinedButton(onPressed: cubit.refresh, child: Text(strings.refreshInventory)),
        for (final entry in resolution.matches)
          Card(child: ListTile(
            leading: Icon(chosen?.id == entry.id ? Icons.check_circle : Icons.radio_button_unchecked),
            title: Text(entry.identifier), subtitle: Text('${entry.site} · ${entry.label}'),
            onTap: () => setState(() {
              _chosenId = entry.id;
              _chosenSnapshot = state;
              _manual = false;
            }),
          )),
        CheckboxListTile(contentPadding: EdgeInsets.zero, value: _manual,
          title: Text(strings.scanWithoutReference),
          subtitle: Text(strings.scanUnverified),
          onChanged: (value) => setState(() {
            _manual = value ?? false;
            _chosenId = null;
            _chosenSnapshot = null;
          })),
        const SizedBox(height: 16),
        AppSectionHeader(title: strings.chooseWork),
        for (final kind in WorkKind.values)
          Card(child: ListTile(leading: Icon(kindIcon(kind)), title: Text(kindLabel(kind, strings: strings)),
            enabled: ready, onTap: !ready ? null : () => _select(cubit, state, resolution, kind))),
      ]))));
  }
}
