import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../domain/inventory.dart';
import '../domain/work_session.dart';
import '../features/inventory/presentation/cubit/inventory_cubit.dart';
import 'adaptive_layout.dart';
import 'app.dart' show kindLabel, kindIcon;

class ScanSelection {
  const ScanSelection(this.kind, this.entry);
  final WorkKind kind;
  final InventoryEntry? entry;
}

class ScanResolutionScreen extends StatefulWidget {
  const ScanResolutionScreen({super.key, required this.identifier});
  final String identifier;
  @override
  State<ScanResolutionScreen> createState() => _ScanResolutionScreenState();
}

class _ScanResolutionScreenState extends State<ScanResolutionScreen> {
  String? _chosenId;
  bool _manual = false;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<InventoryCubit>();
    final state = cubit.state;
    final matches = exactDeviceMatches(state.entries, widget.identifier);
    final reliable = state.canSelect;
    InventoryEntry? selected;
    if (reliable && !_manual) {
      if (matches.length == 1) {
        selected = matches.single;
      } else {
        for (final entry in matches) {
          if (entry.id == _chosenId) selected = entry;
        }
      }
    }
    final ready = _manual || selected != null;
    final chosen = selected;
    return Scaffold(appBar: AppBar(title: const Text('Identifikasi perangkat')),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.identifier, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(!reliable ? 'Inventory belum dapat dipastikan.' :
          matches.isEmpty ? 'Tidak ditemukan exact match pada inventory contoh.' :
          matches.length == 1 ? 'Satu kecocokan lokal ditemukan.' :
          'Beberapa kecocokan ditemukan. Pilih site yang tepat.'),
        const Text('Kecocokan lokal bukan verifikasi server atau bukti perangkat terhubung.'),
        if (state.busy) const LinearProgressIndicator(),
        if (!reliable && !state.busy)
          OutlinedButton(onPressed: cubit.refresh, child: const Text('Muat ulang inventory')),
        if (reliable)
          for (final entry in matches)
            Card(child: ListTile(
              leading: Icon(chosen?.id == entry.id ? Icons.check_circle : Icons.radio_button_unchecked),
              title: Text(entry.identifier), subtitle: Text('${entry.site} · ${entry.label}'),
              onTap: () => setState(() { _chosenId = entry.id; _manual = false; }),
            )),
        CheckboxListTile(contentPadding: EdgeInsets.zero, value: _manual,
          title: const Text('Gunakan identifier tanpa referensi inventory'),
          subtitle: const Text('Dicatat sebagai identitas yang belum diverifikasi.'),
          onChanged: (value) => setState(() => _manual = value ?? false)),
        const SizedBox(height: 16),
        Text('Pilih pekerjaan', style: Theme.of(context).textTheme.titleLarge),
        for (final kind in WorkKind.values)
          Card(child: ListTile(leading: Icon(kindIcon(kind)), title: Text(kindLabel(kind)),
            enabled: ready, onTap: !ready ? null : () =>
              Navigator.of(context).pop(ScanSelection(kind, chosen)))),
      ]))));
  }
}
