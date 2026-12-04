import 'dart:async';
import 'package:flutter/material.dart';
import 'adaptive_layout.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../core/domain/result/result.dart';
import '../features/work_sessions/domain/demo_work_repository.dart';
import '../features/work_sessions/presentation/bloc/demo_work_bloc.dart';
import '../features/work_sessions/presentation/work_failure_message.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';
import 'inventory_screen.dart';
import '../domain/inventory.dart';
import 'calibration_chart.dart';

class WorkEditor extends StatefulWidget {
  const WorkEditor({super.key, required this.initial});
  final WorkSession initial;
  @override
  State<WorkEditor> createState() => _WorkEditorState();
}

class _WorkEditorState extends State<WorkEditor> with WidgetsBindingObserver {
  late final TextEditingController _unit, _device, _notes, _capacity, _readingUnit,
      _placement, _config, _symptoms, _actions, _result, _volume, _reading;
  late final List<CalibrationPoint> _points;
  late final Set<String> _checked;
  late String _maintenanceType;
  InventoryReference? _vehicleReference, _deviceReference;
  late int _revision;
  int _editGeneration = 0, _savedGeneration = 0;
  Timer? _timer;
  bool _writing = false, _closing = false, _allowPop = false;
  String? _saveError;
  bool get _dirty => _editGeneration != _savedGeneration;
  bool get _readOnly => widget.initial.state == WorkState.completedLocally;
  List<TextEditingController> get _controllers => [_unit, _device, _notes, _capacity,
    _readingUnit, _placement, _config, _symptoms, _actions, _result, _volume, _reading];

  @override
  void initState() {
    super.initState();
    final s = widget.initial;
    _unit = TextEditingController(text: s.unit);
    _device = TextEditingController(text: s.device);
    _notes = TextEditingController(text: s.notes);
    _capacity = TextEditingController(text: s.rawCapacity.isNotEmpty ? s.rawCapacity : s.tankCapacity?.toString() ?? '');
    _readingUnit = TextEditingController(text: s.readingUnit);
    _placement = TextEditingController(text: s.placement);
    _config = TextEditingController(text: s.configurationNotes);
    _symptoms = TextEditingController(text: s.symptoms);
    _actions = TextEditingController(text: s.actionsTaken);
    _result = TextEditingController(text: s.resultNotes);
    _volume = TextEditingController(text: s.pendingVolume);
    _reading = TextEditingController(text: s.pendingReading);
    _points = List.of(s.points);
    _checked = Set.of(s.checkedItems);
    _maintenanceType = s.maintenanceType;
    _vehicleReference = s.vehicleReference;
    _deviceReference = s.deviceReference;
    _revision = s.revision;
    for (final c in _controllers) { c.addListener(_changed); }
    WidgetsBinding.instance.addObserver(this);
    if (!_readOnly && s.revision == 0) {
      // Also persists a newly scanned identifier before further editing.
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _changed(); });
    }
  }

  void _changed() {
    if (!mounted || _readOnly || _closing) return;
    setState(() {
      if (_vehicleReference?.identifier != _unit.text.trim()) _vehicleReference = null;
      if (_deviceReference?.identifier != _device.text.trim()) _deviceReference = null;
      _editGeneration++;
    });
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (_closing || _readOnly || !_dirty) return;
    _timer = Timer(const Duration(milliseconds: 650), () => unawaited(_persist()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _timer?.cancel();
      if (_dirty && !_writing && !_closing) unawaited(_persist());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final c in _controllers) { c.dispose(); }
    super.dispose();
  }

  void _message(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  double? _number(String value) {
    final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  void _addPoint() {
    final volume = _number(_volume.text), reading = _number(_reading.text);
    if (volume == null || reading == null || volume < 0) {
      _message('Masukkan volume dan nilai sensor yang valid.');
      return;
    }
    _points.add(CalibrationPoint(volume: volume, reading: reading));
    _volume.clear();
    _reading.clear();
    _changed();
  }

  WorkSession _snapshot() {
    final s = widget.initial;
    return WorkSession(id: s.id, kind: s.kind, createdAt: s.createdAt,
      updatedAt: DateTime.now().toUtc(), unit: _unit.text.trim(), device: _device.text.trim(),
      notes: _notes.text, tankCapacity: _number(_capacity.text), readingUnit: _readingUnit.text.trim(),
      points: _points, revision: _revision, rawCapacity: _capacity.text,
      pendingVolume: _volume.text, pendingReading: _reading.text,
      vehicleReference: _vehicleReference, deviceReference: _deviceReference,
      placement: _placement.text, configurationNotes: _config.text,
      maintenanceType: _maintenanceType, symptoms: _symptoms.text,
      actionsTaken: _actions.text, resultNotes: _result.text,
      checkedItems: _checked, structured: true);
  }

  Future<bool> _persist({bool complete = false, bool close = false}) async {
    if (_writing || _readOnly || !mounted) return false;
    _timer?.cancel();
    final snapshot = _snapshot();
    if (complete) {
      final errors = validateCompletion(snapshot);
      if (errors.isNotEmpty) { _message(errors.join('\n')); return false; }
    }
    final generation = _editGeneration;
    setState(() { _writing = true; _closing = close; _saveError = null; });
    final bloc = context.read<DemoWorkBloc>();
    final Result<LocalWorkReceipt> result;
    try {
      result = await bloc.save(snapshot, complete: complete);
    } on Object {
      if (mounted) {
        setState(() {
          _writing = false;
          _closing = false;
          _saveError = 'Status penyimpanan belum dapat dikonfirmasi. Periksa draft sebelum mencoba lagi.';
        });
      }
      rethrow;
    }
    final ok = result is Ok<LocalWorkReceipt>;
    if (!mounted) return ok;
    setState(() {
      _writing = false;
      _closing = false;
      switch (result) {
        case Ok<LocalWorkReceipt>(:final value):
          _revision = value.revision;
          _savedGeneration = generation;
          if (close) _allowPop = true;
        case Err<LocalWorkReceipt>(:final failure):
          _saveError = workFailureMessage(failure);
      }
    });
    if (ok && close) {
      Navigator.of(context).pop();
    } else if (ok && _dirty) {
      _schedule();
    }
    return ok;
  }

  Future<void> _leave() async {
    if (_writing || _closing || _allowPop) return;
    if (_dirty || _saveError != null) await _persist(close: true);
  }

  Future<void> _pick(InventoryKind kind, TextEditingController target) async {
    final selected = await Navigator.of(context).push<InventoryEntry>(
      MaterialPageRoute(builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Pilih dari inventory lokal')),
        body: InventoryScreen(kind: kind, picking: true),
      )),
    );
    if (!mounted || selected == null || _closing || _allowPop) return;
    target.text = selected.identifier;
    final ref = InventoryReference(id: selected.id, identifier: selected.identifier.trim(), site: selected.site);
    if (kind == InventoryKind.vehicle) {
      _vehicleReference = ref;
    } else {
      _deviceReference = ref;
    }
    _changed();
  }

  Widget _field(TextEditingController controller, String label,
      {int lines = 1, bool numeric = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(controller: controller, readOnly: _readOnly || _closing,
      maxLines: lines, keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
      decoration: InputDecoration(labelText: label)),
  );

  Widget _section(String label) => Padding(padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(label, style: Theme.of(context).textTheme.titleLarge));

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _allowPop || (!_dirty && !_writing && _saveError == null),
    onPopInvokedWithResult: (didPop, _) { if (!didPop) unawaited(_leave()); },
    child: Scaffold(
      appBar: AppBar(title: Text(kindLabel(widget.initial.kind))),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(_readOnly ? 'Selesai lokal · Belum dikirim' : _writing ? 'Menyimpan lokal…' :
          _dirty ? 'Perubahan belum tersimpan' : _revision == 0 ? 'Draft belum tersimpan' : 'Draft tersimpan lokal'),
        if (_saveError != null) Text(_saveError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 16),
        _section('Identifikasi'),
        _field(_unit, 'Identitas kendaraan'),
        if (_vehicleReference != null) Text('Referensi lokal · ${_vehicleReference!.site}'),
        if (!_readOnly) OutlinedButton(onPressed: _closing ? null : () => _pick(InventoryKind.vehicle, _unit),
          child: const Text('Pilih kendaraan lokal')),
        const SizedBox(height: 12),
        _field(_device, 'Identitas GPS / External ID'),
        if (_deviceReference != null) Text('Referensi lokal · ${_deviceReference!.site}'),
        if (!_readOnly) OutlinedButton(onPressed: _closing ? null : () => _pick(InventoryKind.device, _device),
          child: const Text('Pilih GPS lokal')),
        if (widget.initial.kind == WorkKind.installation) ...[
          _section('Dokumentasi pemasangan'),
          _field(_placement, 'Lokasi pemasangan', lines: 2),
          _field(_config, 'Catatan kondisi konfigurasi eksternal dan pemeriksaan sambungan', lines: 3),
          const Text('Checklist dokumentasi contoh, bukan SOP keselamatan atau verifikasi perangkat.'),
          for (final item in installationChecklist.entries)
            CheckboxListTile(contentPadding: EdgeInsets.zero, title: Text(item.value),
              value: _checked.contains(item.key), onChanged: _readOnly || _closing ? null : (value) {
                if (value == true) { _checked.add(item.key); } else { _checked.remove(item.key); }
                _changed();
              }),
        ],
        if (widget.initial.kind == WorkKind.maintenance) ...[
          _section('Dokumentasi maintenance'),
          DropdownButtonFormField<String>(
            initialValue: maintenanceTypes.containsKey(_maintenanceType) ? _maintenanceType : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Jenis maintenance'),
            items: maintenanceTypes.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
            onChanged: _readOnly || _closing ? null : (value) { _maintenanceType = value ?? ''; _changed(); }),
          const SizedBox(height: 12),
          _field(_symptoms, 'Kondisi awal / gejala', lines: 3),
          _field(_actions, 'Tindakan yang dilakukan', lines: 3),
          _field(_result, 'Hasil pemeriksaan', lines: 3),
        ],
        _section('Catatan'),
        _field(_notes, 'Catatan tambahan / hasil pekerjaan', lines: 4),
        if (widget.initial.kind == WorkKind.calibration) ...[
          _section('Pengukuran'),
          _field(_capacity, 'Kapasitas tangki (L)', numeric: true),
          _field(_readingUnit, 'Satuan pembacaan sensor (raw, mV, dll.)'),
          for (var i = 0; i < _points.length; i++)
            ListTile(contentPadding: EdgeInsets.zero,
              title: Text('${_points[i].volume} L'),
              subtitle: Text('Nilai sensor: ${_points[i].reading}'),
              trailing: _readOnly ? null : IconButton(tooltip: 'Hapus titik',
                onPressed: _closing ? null : () { _points.removeAt(i); _changed(); },
                icon: const Icon(Icons.delete_outline))),
          if (!_readOnly) ...[
            _field(_volume, 'Volume pengukuran (L)', numeric: true),
            _field(_reading, 'Nilai sensor', numeric: true),
            OutlinedButton.icon(onPressed: _closing ? null : _addPoint,
              icon: const Icon(Icons.add), label: const Text('Tambah titik')),
          ],
          const SizedBox(height: 12),
          CalibrationChart(points: List.of(_points), readingUnit: _readingUnit.text),
          const Padding(padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Grafik dan validasi lokal saja. Bukan hasil konversi atau verifikasi FMS.')),
        ],
        if (!_readOnly) ...[
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _writing ? null : () => _persist(close: true),
            child: const Text('Simpan draft dan tutup')),
          FilledButton(onPressed: _writing ? null : () => _persist(complete: true, close: true),
            child: const Text('Selesaikan pencatatan lokal')),
          if (_writing) const LinearProgressIndicator(),
        ],
      ]))),
    ),
  );
}
