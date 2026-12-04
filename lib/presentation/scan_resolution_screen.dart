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
  const ScanResolutionScreen({super.key, required this.identifier});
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
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('Inventory berubah. Periksa pilihan kembali.'),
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
    final cubit = context.watch<InventoryCubit>();
    final state = cubit.state;
    final result = resolveDemoScan(raw: widget.identifier,
      entries: state.entries, canSelect: state.canSelect);
    if (result is! Ok<ScanResolution>) {
      return Scaffold(appBar: AppBar(title: const Text('Identifikasi perangkat')),
        body: const SafeArea(child: Padding(padding: EdgeInsets.all(16),
          child: Text('Identifier tidak valid. Kembali dan scan ulang.'))));
    }
    final resolution = result.value;
    final chosenId = identical(_chosenSnapshot, state) ? _chosenId : null;
    final selected = chooseDemoScan(resolution, manual: _manual, chosenId: chosenId);
    final ready = selected is Ok<InventoryEntry?>;
    final chosen = selected is Ok<InventoryEntry?> ? selected.value : null;
    final message = switch (resolution.kind) {
      ScanMatchKind.unavailable => 'Inventory belum dapat dipastikan.',
      ScanMatchKind.noMatch => 'Tidak ditemukan exact match pada inventory contoh.',
      ScanMatchKind.unique => 'Satu kecocokan lokal ditemukan.',
      ScanMatchKind.ambiguous => 'Beberapa kecocokan ditemukan. Pilih site yang tepat.',
      ScanMatchKind.inconsistent => 'Referensi inventory tidak konsisten. Muat ulang atau catat manual.',
    };
    return Scaffold(appBar: AppBar(title: const Text('Identifikasi perangkat')),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(resolution.identifier, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(message),
        const Text('Kecocokan lokal bukan verifikasi server atau bukti perangkat terhubung.'),
        if (state.busy) const LinearProgressIndicator(),
        if ((!state.canSelect || resolution.kind == ScanMatchKind.inconsistent) && !state.busy)
          OutlinedButton(onPressed: cubit.refresh, child: const Text('Muat ulang inventory')),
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
          title: const Text('Gunakan identifier tanpa referensi inventory'),
          subtitle: const Text('Dicatat sebagai identitas yang belum diverifikasi.'),
          onChanged: (value) => setState(() {
            _manual = value ?? false;
            _chosenId = null;
            _chosenSnapshot = null;
          })),
        const SizedBox(height: 16),
        Text('Pilih pekerjaan', style: Theme.of(context).textTheme.titleLarge),
        for (final kind in WorkKind.values)
          Card(child: ListTile(leading: Icon(kindIcon(kind)), title: Text(kindLabel(kind)),
            enabled: ready, onTap: !ready ? null : () => _select(cubit, state, resolution, kind))),
      ]))));
  }
}
