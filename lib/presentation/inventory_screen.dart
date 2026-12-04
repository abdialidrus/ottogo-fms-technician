import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../domain/inventory.dart';
import 'inventory_controller.dart';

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

  Future<void> _edit([InventoryEntry? entry]) async {
    if (widget.kind == InventoryKind.vehicle) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _InventoryEditor(kind: widget.kind, initial: entry)));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<InventoryController>();
    final search = _search.text.trim().toUpperCase();
    final entries = state.entries.where((entry) => entry.kind == widget.kind &&
      (search.isEmpty || entry.identifier.toUpperCase().contains(search) ||
        entry.site.toUpperCase().contains(search) || entry.label.toUpperCase().contains(search)))
      .toList(growable: false);
    return Column(children: [
      Padding(padding: const EdgeInsets.all(16), child: Column(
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
            if (widget.kind == InventoryKind.device)
              Expanded(child: OutlinedButton.icon(onPressed: state.busy ? null : () => _edit(),
                icon: const Icon(Icons.add), label: Text('Tambah $_name')))
            else const Expanded(child: Text('Kendaraan existing · hanya baca')),
            IconButton(onPressed: state.busy ? null : state.refresh,
              tooltip: 'Muat ulang', icon: const Icon(Icons.refresh)),
          ]),
          if (state.error != null) Text(state.error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (state.busy) const LinearProgressIndicator(),
        ])),
      Expanded(child: !state.loaded
        ? Center(child: state.busy ? const CircularProgressIndicator() :
            const Text('Belum dapat memuat inventory.'))
        : entries.isEmpty ? const Center(child: Text('Tidak ada hasil lokal.'))
        : ListView.builder(itemCount: entries.length, padding: const EdgeInsets.symmetric(horizontal: 16),
          itemBuilder: (_, i) {
            final entry = entries[i];
            return Card(child: ListTile(
              title: Text(entry.identifier), subtitle: Text('${entry.site} · ${entry.label}'),
              trailing: Icon(widget.picking ? Icons.check : widget.kind == InventoryKind.vehicle ? Icons.chevron_right : Icons.edit_outlined),
              onTap: state.busy ? null : () {
                if (widget.picking) { Navigator.of(context).pop(entry); }
                else if (widget.kind == InventoryKind.vehicle) {
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _VehicleDemoDetail(entry: entry)));
                } else { _edit(entry); }
              },
            ));
          })),
    ]);
  }
}

class _InventoryEditor extends StatefulWidget {
  const _InventoryEditor({required this.kind, this.initial});
  final InventoryKind kind;
  final InventoryEntry? initial;
  @override
  State<_InventoryEditor> createState() => _InventoryEditorState();
}

class _InventoryEditorState extends State<_InventoryEditor> {
  late final TextEditingController _identifier, _site, _label;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _identifier = TextEditingController(text: widget.initial?.identifier ?? '');
    _site = TextEditingController(text: widget.initial?.site ?? '');
    _label = TextEditingController(text: widget.initial?.label ?? '');
  }

  @override
  void dispose() {
    _identifier.dispose(); _site.dispose(); _label.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_identifier.text.trim().isEmpty || _site.text.trim().isEmpty) {
      setState(() => _error = 'Identitas dan site contoh wajib diisi.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    final entry = InventoryEntry(id: widget.initial?.id ?? const Uuid().v4(),
      kind: widget.kind, identifier: _identifier.text, site: _site.text,
      label: _label.text, updatedAt: DateTime.now().toUtc());
    final error = await context.read<InventoryController>().save(entry);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() { _saving = false; _error = error; });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_saving,
    child: Scaffold(appBar: AppBar(title: const Text('Inventory lokal')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Gunakan identifier sintetis. Perubahan tidak dikirim ke FMS.'),
        const SizedBox(height: 16),
        TextField(controller: _identifier, enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Identifier contoh')),
        const SizedBox(height: 12),
        TextField(controller: _site, enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Site contoh')),
        const SizedBox(height: 12),
        TextField(controller: _label, enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Deskripsi/model contoh')),
        if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 16),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Simpan lokal')),
        if (_saving) const LinearProgressIndicator(),
      ])),
    ));
}

class _VehicleDemoDetail extends StatelessWidget {
  const _VehicleDemoDetail({required this.entry});
  final InventoryEntry entry;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail kendaraan')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Inventory contoh · hanya baca · bukan data FMS.'),
      ListTile(title: const Text('Identitas kendaraan'), subtitle: Text(entry.identifier)),
      ListTile(title: const Text('Site contoh'), subtitle: Text(entry.site)),
      ListTile(title: const Text('Deskripsi'), subtitle: Text(entry.label)),
      const Card(child: ListTile(title: Text('Hour Meter dan Odometer'),
        subtitle: Text('Belum ada snapshot meter terverifikasi. Integrasi operasional belum diaktifkan.'))),
    ])),
  );
}
