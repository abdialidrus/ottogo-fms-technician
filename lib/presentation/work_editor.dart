import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../domain/work_session.dart';
import 'app.dart' show kindLabel;
import 'work_controller.dart';
import 'inventory_screen.dart';
import '../domain/inventory.dart';

class WorkEditor extends StatefulWidget {
  const WorkEditor({super.key, required this.initial});
  final WorkSession initial;
  @override
  State<WorkEditor> createState() => _WorkEditorState();
}

class _WorkEditorState extends State<WorkEditor> {
  late final TextEditingController _unit, _device, _notes, _capacity, _readingUnit;
  final _volume = TextEditingController();
  final _reading = TextEditingController();
  late final List<CalibrationPoint> _points;
  bool _dirty = false;
  bool _saving = false;
  bool _allowPop = false;
  bool get _readOnly => widget.initial.state == WorkState.completedLocally;

  @override
  void initState() {
    super.initState();
    final s = widget.initial;
    _unit = TextEditingController(text: s.unit);
    _device = TextEditingController(text: s.device);
    _notes = TextEditingController(text: s.notes);
    _capacity = TextEditingController(text: s.tankCapacity?.toString() ?? '');
    _readingUnit = TextEditingController(text: s.readingUnit);
    _points = List.of(s.points);
    for (final c in [_unit, _device, _notes, _capacity, _readingUnit, _volume, _reading]) {
      c.addListener(_markDirty);
    }
  }

  void _markDirty() {
    if (!_dirty && mounted) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    for (final c in [_unit, _device, _notes, _capacity, _readingUnit, _volume, _reading]) {
      c.dispose();
    }
    super.dispose();
  }

  void _message(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  double? _number(String value) => double.tryParse(value.trim().replaceAll(',', '.'));

  void _addPoint() {
    final volume = _number(_volume.text), reading = _number(_reading.text);
    if (volume == null || reading == null || !volume.isFinite || !reading.isFinite || volume < 0) {
      _message('Masukkan volume dan nilai sensor yang valid.');
      return;
    }
    setState(() {
      _points.add(CalibrationPoint(volume: volume, reading: reading));
      _dirty = true;
    });
    _volume.clear();
    _reading.clear();
  }

  Future<void> _save(bool complete) async {
    if (_saving || _readOnly) return;
    if (_volume.text.trim().isNotEmpty || _reading.text.trim().isNotEmpty) {
      _message('Tambahkan atau kosongkan titik pengukuran yang belum disimpan.');
      return;
    }
    final capacity = _number(_capacity.text);
    if (_capacity.text.trim().isNotEmpty && (capacity == null || !capacity.isFinite)) {
      _message('Kapasitas tangki tidak valid.');
      return;
    }
    final s = widget.initial;
    final draft = WorkSession(id: s.id, kind: s.kind, createdAt: s.createdAt,
      updatedAt: DateTime.now().toUtc(), unit: _unit.text.trim(), device: _device.text.trim(),
      notes: _notes.text, tankCapacity: capacity, readingUnit: _readingUnit.text.trim(),
      points: _points);
    if (complete) {
      final errors = validateCompletion(draft);
      if (errors.isNotEmpty) { _message(errors.join('\n')); return; }
    }
    setState(() => _saving = true);
    final ok = await context.read<WorkController>().save(draft, complete: complete);
    if (!mounted) return;
    if (ok) {
      setState(() { _dirty = false; _saving = false; _allowPop = true; });
      Navigator.of(context).pop();
    } else {
      setState(() => _saving = false);
      _message('Data belum tersimpan. Coba kembali.');
    }
  }

  Future<void> _confirmDiscard() async {
    if (_saving || _allowPop || !_dirty) return;
    final discard = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Buang perubahan belum tersimpan?'),
      content: const Text('Draft yang sudah disimpan sebelumnya tetap tersedia.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Lanjut edit')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Buang')),
      ],
    ));
    if (discard == true && mounted) {
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
    }
  }

  Future<void> _pick(InventoryKind kind, TextEditingController target) async {
    final selected = await Navigator.of(context).push<InventoryEntry>(
      MaterialPageRoute(builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Pilih dari inventory lokal')),
        body: InventoryScreen(kind: kind, picking: true),
      )),
    );
    if (mounted && selected != null) target.text = selected.identifier;
  }

  Widget _field(TextEditingController controller, String label,
      {int lines = 1, bool numeric = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(controller: controller, readOnly: _readOnly || _saving,
      maxLines: lines, keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
      decoration: InputDecoration(labelText: label)),
  );

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _allowPop || (!_dirty && !_saving),
    onPopInvokedWithResult: (didPop, _) { if (!didPop) _confirmDiscard(); },
    child: Scaffold(
      appBar: AppBar(title: Text(kindLabel(widget.initial.kind))),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(_readOnly ? 'Selesai lokal · Belum dikirim' : 'Draft lokal · Simpan secara berkala'),
        const SizedBox(height: 16),
        _field(_unit, 'Identitas kendaraan'),
        if (!_readOnly) OutlinedButton(onPressed: _saving ? null : () => _pick(InventoryKind.vehicle, _unit),
          child: const Text('Pilih kendaraan lokal')),
        const SizedBox(height: 12),
        _field(_device, 'Identitas GPS / External ID'),
        if (!_readOnly) OutlinedButton(onPressed: _saving ? null : () => _pick(InventoryKind.device, _device),
          child: const Text('Pilih GPS lokal')),
        const SizedBox(height: 12),
        _field(_notes, 'Catatan kondisi, tindakan dan hasil', lines: 4),
        if (widget.initial.kind == WorkKind.calibration) ...[
          _field(_capacity, 'Kapasitas tangki (L)', numeric: true),
          _field(_readingUnit, 'Satuan pembacaan sensor (raw, mV, dll.)'),
          Text('Titik pengukuran', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          for (var i = 0; i < _points.length; i++)
            ListTile(contentPadding: EdgeInsets.zero,
              title: Text('${_points[i].volume} L'),
              subtitle: Text('Nilai sensor: ${_points[i].reading}'),
              trailing: _readOnly ? null : IconButton(
                tooltip: 'Hapus titik', onPressed: _saving ? null : () => setState(() {
                  _points.removeAt(i); _dirty = true;
                }), icon: const Icon(Icons.delete_outline))),
          if (!_readOnly) ...[
            _field(_volume, 'Volume pengukuran (L)', numeric: true),
            _field(_reading, 'Nilai sensor', numeric: true),
            OutlinedButton.icon(onPressed: _saving ? null : _addPoint,
              icon: const Icon(Icons.add), label: const Text('Tambah titik')),
          ],
          const Padding(padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Validasi pencatatan lokal saja. Belum memvalidasi algoritma atau SOP sensor FMS.')),
        ],
        if (!_readOnly) ...[
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _saving ? null : () => _save(false),
            child: const Text('Simpan draft')),
          FilledButton(onPressed: _saving ? null : () => _save(true),
            child: const Text('Selesaikan pencatatan lokal')),
          if (_saving) const LinearProgressIndicator(),
        ],
      ])),
    ),
  );
}
