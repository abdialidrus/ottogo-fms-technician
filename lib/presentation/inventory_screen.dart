import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../domain/inventory.dart';
import 'inventory_controller.dart';
import 'adaptive_layout.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key, required this.kind, this.picking = false});
  final InventoryKind kind;
  final bool picking;
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _search = TextEditingController();
  String get _name => widget.kind == InventoryKind.vehicle ? 'kendaraan' : 'GPS';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<InventoryController>();
    final search = _search.text.trim().toUpperCase();
    final entries = state.entries.where((entry) => entry.kind == widget.kind &&
      (search.isEmpty || entry.identifier.toUpperCase().contains(search) ||
        entry.site.toUpperCase().contains(search) || entry.label.toUpperCase().contains(search)))
      .toList(growable: false);
    return AdaptiveContent(child: CustomScrollView(slivers: [
      SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Inventory contoh lokal — bukan data FMS atau assignment resmi.'),
          const SizedBox(height: 12),
          TextField(controller: _search, onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: 'Cari $_name atau site contoh',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(tooltip: 'Hapus pencarian', icon: const Icon(Icons.clear),
                onPressed: () { _search.clear(); setState(() {}); }))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text('Inventory $_name existing · hanya baca')),
            IconButton(onPressed: state.busy ? null : state.refresh,
              tooltip: 'Muat ulang', icon: const Icon(Icons.refresh)),
          ]),
          if (state.error != null) Text(state.error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (state.busy) const LinearProgressIndicator(),
        ]))),
      if (!state.loaded || entries.isEmpty)
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(24),
          child: Center(child: !state.loaded && state.busy ? const CircularProgressIndicator() :
            Text(!state.loaded ? 'Belum dapat memuat inventory.' : 'Tidak ada hasil lokal.'))))
      else SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(itemCount: entries.length, itemBuilder: (_, i) {
          final entry = entries[i];
          return Card(child: ListTile(
            title: Text(entry.identifier), subtitle: Text('${entry.site} · ${entry.label}'),
            trailing: Icon(widget.picking ? Icons.check : Icons.chevron_right),
            onTap: state.busy ? null : () {
              if (widget.picking) { Navigator.of(context).pop(entry); }
              else {
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _InventoryDemoDetail(entry: entry)));
              }
            },
          ));
        })),
    ]));
  }
}

class _InventoryDemoDetail extends StatelessWidget {
  const _InventoryDemoDetail({required this.entry});
  final InventoryEntry entry;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(entry.kind == InventoryKind.vehicle ? 'Detail kendaraan' : 'Detail GPS')),
    body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
      child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Inventory contoh · hanya baca · bukan data FMS.'),
      ListTile(title: Text(entry.kind == InventoryKind.vehicle ? 'Identitas kendaraan' : 'External ID contoh'), subtitle: Text(entry.identifier)),
      ListTile(title: const Text('Site contoh'), subtitle: Text(entry.site)),
      ListTile(title: const Text('Deskripsi'), subtitle: Text(entry.label)),
      if (entry.kind == InventoryKind.vehicle)
        const Card(child: ListTile(title: Text('Hour Meter dan Odometer'),
        subtitle: Text('Belum ada snapshot meter terverifikasi. Integrasi operasional belum diaktifkan.')))
      else const Card(child: ListTile(title: Text('Status pemasangan belum terverifikasi'),
        subtitle: Text('Data contoh bukan bukti assignment atau kondisi GPS.'))),
    ]))),
  );
}
