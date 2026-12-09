import 'dart:async';
import 'package:flutter/material.dart';
import 'adaptive_layout.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../core/domain/result/result.dart';
import '../features/work_sessions/domain/demo_work_repository.dart';
import '../features/work_sessions/presentation/bloc/demo_work_bloc.dart';
import '../features/work_sessions/presentation/work_failure_message.dart';
import '../features/work_sessions/presentation/work_review_summary.dart';
import '../l10n/app_formats.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';
import 'inventory_screen.dart';
import '../domain/inventory.dart';
import 'calibration_chart.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/field_labels.dart';
import '../core/domain/failure/failure.dart';
import '../core/design_system/components/app_action_button.dart';
import '../core/design_system/components/app_confirmation_dialog.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/theme/app_semantic_colors.dart';

class WorkEditor extends StatefulWidget {
  const WorkEditor({super.key, required this.initial, this.onCompleted, this.onOpenDocuments});
  final WorkSession initial;
  final ValueChanged<LocalWorkReceipt>? onCompleted;
  final Future<void> Function(WorkSession)? onOpenDocuments;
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
  Failure? _saveError;
  bool _uncertainSave = false;
  Failure? _refreshFailure;
  bool _confirming = false, _recovering = false;
  bool _showIssues = false, _manualSaveRequired = false;
  late DateTime? _lastSavedAt;
  bool get _saveBlocked => _uncertainSave || _saveError != null || _refreshFailure != null;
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
    _lastSavedAt = s.revision > 0 ? s.updatedAt : null;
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
    if (_closing || _readOnly || !_dirty || _writing || _confirming ||
        _recovering || _saveBlocked || _manualSaveRequired) return;
    _timer = Timer(const Duration(milliseconds: 650), () => unawaited(_persist()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _timer?.cancel();
      if (_dirty && !_writing && !_closing && !_confirming && !_recovering && !_saveBlocked && !_manualSaveRequired) {
        unawaited(_persist());
      }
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
      _message(AppLocalizations.of(context).workInvalidPoint);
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

  Future<bool> _persist({bool complete = false, bool close = false, WorkSession? reviewed}) async {
    if (_writing || _readOnly || !mounted || _saveBlocked || _recovering) return false;
    final snapshot = reviewed ?? _snapshot();
    if (complete) {
      final errors = completionIssues(snapshot);
      if (errors.isNotEmpty) {
        setState(() => _showIssues = true);
        return false;
      }
    }
    _timer?.cancel();
    final generation = _editGeneration;
    setState(() { _writing = true; _closing = close; });
    final bloc = context.read<DemoWorkBloc>();
    final Result<LocalWorkReceipt> result;
    try {
      result = await bloc.save(snapshot, complete: complete);
    } on Object {
      if (mounted) {
        setState(() {
          _writing = false;
          _closing = false;
          _uncertainSave = true;
        });
      }
      return false;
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
          _lastSavedAt = snapshot.updatedAt;
          _refreshFailure = value.refreshFailure;
          _manualSaveRequired = false;
          if (close) _allowPop = true;
        case Err<LocalWorkReceipt>(:final failure):
          _saveError = failure;
      }
    });
    if (ok && close) {
      if (complete && result is Ok<LocalWorkReceipt> && result.value.completedLocally) {
        widget.onCompleted?.call(result.value);
      }
      Navigator.of(context).pop();
    } else if (ok && _dirty && !_saveBlocked) {
      _schedule();
    }
    return ok;
  }

  /// A known failure requires a fresh local read of the exact draft revision.
  /// An uncertain write is never retried by this editor.
  Future<void> _recover() async {
    if (_writing || _closing || _confirming || _recovering || _uncertainSave || !_saveBlocked) return;
    setState(() => _recovering = true);
    final bloc = context.read<DemoWorkBloc>();
    try {
      final result = await bloc.refresh();
      if (!mounted || result is! Ok<void> || !bloc.state.canOpen) return;
      final records = bloc.state.sessions.where((s) => s.id == widget.initial.id).toList();
      final exact = _revision == 0 ? records.isEmpty : records.length == 1 &&
        records.single.state == WorkState.draft && records.single.revision == _revision;
      if (!exact) {
        _message(AppLocalizations.of(context).workRecoveryMismatch);
        return;
      }
      setState(() { _saveError = null; _refreshFailure = null; _manualSaveRequired = true; });
      _message(AppLocalizations.of(context).workRecoveryReady);
    } on Object {
      // Do not clear the original failure on an unsuccessful read.
    } finally {
      if (mounted) setState(() => _recovering = false);
    }
  }

  Future<void> _leave() async {
    if (_writing || _closing || _allowPop || _confirming || _recovering) return;
    if (_saveBlocked || _manualSaveRequired) {
      final strings = AppLocalizations.of(context);
      setState(() => _confirming = true);
      try {
        final accepted = await showAppConfirmationDialog(context: context,
          title: strings.workExitReview, message: strings.workExitReviewNotice,
          cancelLabel: strings.cancel, confirmLabel: strings.workExitReview);
        if (!mounted || !accepted) return;
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      } finally {
        if (mounted) setState(() => _confirming = false);
      }
      return;
    }
    if (_dirty) await _persist(close: true);
  }

  Future<void> _pick(InventoryKind kind, TextEditingController target) async {
    final selected = await Navigator.of(context).push<InventoryEntry>(
      MaterialPageRoute(builder: (_) => Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context).workPickInventory)),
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
    child: AppSectionHeader(title: label));

  Future<void> _confirmCompletion() async {
    if (_confirming || _writing || _closing || _readOnly || _recovering || _saveBlocked) return;
    final strings = AppLocalizations.of(context);
    final snapshot = _snapshot();
    final issues = completionIssues(snapshot);
    setState(() => _showIssues = true);
    if (issues.isNotEmpty) return;
    final generation = _editGeneration;
    final revision = _revision;
    _timer?.cancel();
    setState(() => _confirming = true);
    try {
      final accepted = await showDialog<bool>(context: context, builder: (dialogContext) =>
        AlertDialog(scrollable: true, title: Text(strings.workConfirmComplete),
          content: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(strings.workConfirmBody),
              const SizedBox(height: 12),
              WorkReviewSummary(session: snapshot),
            ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel)),
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.workComplete)),
          ])) == true;
      if (!mounted || !accepted || _allowPop || _closing || _writing) return;
      if (generation != _editGeneration || revision != _revision || _saveBlocked) {
        _message(AppLocalizations.of(context).workChangedReview);
        return;
      }
      await _persist(complete: true, close: true, reviewed: snapshot);
    } finally {
      if (mounted) {
        setState(() => _confirming = false);
        if (!_allowPop) _schedule();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final issues = _readOnly ? const <WorkCompletionIssue>[] : completionIssues(_snapshot());
    return PopScope<void>(
    canPop: _allowPop || (!_dirty && !_writing && !_saveBlocked && !_confirming && !_recovering && !_manualSaveRequired),
    onPopInvokedWithResult: (didPop, _) { if (!didPop) unawaited(_leave()); },
    child: Scaffold(
      appBar: AppBar(title: Text(kindLabel(widget.initial.kind, strings: strings))),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(_readOnly ? strings.localCompleted : _writing ? strings.workSaving :
          _dirty ? strings.workUnsaved : _revision == 0 ? strings.workNewDraft : strings.workSavedDraft),
        if (_lastSavedAt case final saved?)
          Text(strings.updatedUtc(AppFormats.dateTime(saved.toUtc(), Localizations.localeOf(context)))),
        if (_saveBlocked) ...[
          AppMessage(message: _uncertainSave ? strings.workUncertainSave
            : _refreshFailure != null ? strings.workFailureCommitted
            : workFailureMessage(_saveError!, strings: strings),
            tone: AppTone.warning, icon: Icons.warning_amber, announce: true),
          Text(strings.workAutosavePaused),
          if (!_uncertainSave)
            OutlinedButton.icon(onPressed: _recovering ? null : _recover,
              icon: const Icon(Icons.refresh), label: Text(strings.workCheckSavedRevision)),
          TextButton(onPressed: _recovering ? null : _leave, child: Text(strings.workExitReview)),
        ],
        if (_recovering) const LinearProgressIndicator(),
        if (_manualSaveRequired && !_saveBlocked)
          Text(strings.workRecoveryReady),
        if (_readOnly)
          Card(child: ExpansionTile(title: Text(strings.workReviewSummary),
            childrenPadding: const EdgeInsets.all(12),
            children: [WorkReviewSummary(session: widget.initial)])),
        const SizedBox(height: 16),
        _section(strings.workIdentification),
        _field(_unit, strings.vehicleIdentity),
        if (_vehicleReference != null) Text(strings.workLocalReference(_vehicleReference!.site)),
        if (!_readOnly) OutlinedButton(onPressed: _closing ? null : () => _pick(InventoryKind.vehicle, _unit),
          child: Text(strings.workPickVehicle)),
        const SizedBox(height: 12),
        _field(_device, strings.workDeviceIdentity),
        if (_deviceReference != null) Text(strings.workLocalReference(_deviceReference!.site)),
        if (!_readOnly) OutlinedButton(onPressed: _closing ? null : () => _pick(InventoryKind.device, _device),
          child: Text(strings.workPickGps)),
        if (widget.initial.kind == WorkKind.installation) ...[
          _section(strings.workInstallationNotes),
          _field(_placement, strings.workPlacement, lines: 2),
          _field(_config, strings.workConfigNotes, lines: 3),
          Text(strings.workChecklistNotice),
          for (final item in installationChecklist.entries)
            CheckboxListTile(contentPadding: EdgeInsets.zero, title: Text(checklistLabel(item.key, strings)),
              value: _checked.contains(item.key), onChanged: _readOnly || _closing ? null : (value) {
                if (value == true) { _checked.add(item.key); } else { _checked.remove(item.key); }
                _changed();
              }),
        ],
        if (widget.initial.kind == WorkKind.maintenance) ...[
          _section(strings.workMaintenanceNotes),
          DropdownButtonFormField<String>(
            initialValue: maintenanceTypes.containsKey(_maintenanceType) ? _maintenanceType : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: strings.workMaintenanceType),
            items: maintenanceTypes.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(maintenanceLabel(e.key, strings)))).toList(),
            onChanged: _readOnly || _closing ? null : (value) { _maintenanceType = value ?? ''; _changed(); }),
          const SizedBox(height: 12),
          _field(_symptoms, strings.workSymptoms, lines: 3),
          _field(_actions, strings.workActions, lines: 3),
          _field(_result, strings.workResult, lines: 3),
        ],
        _section(strings.workNotes),
        _field(_notes, strings.workAdditionalNotes, lines: 4),
        if (widget.initial.kind == WorkKind.calibration) ...[
          _section(strings.workMeasurements),
          _field(_capacity, strings.workTankCapacity, numeric: true),
          _field(_readingUnit, strings.workSensorUnit),
          for (var i = 0; i < _points.length; i++)
            ListTile(contentPadding: EdgeInsets.zero,
              title: Text(strings.workLiters(measurementLabel(_points[i].volume, language))),
              subtitle: Text(strings.workReadingValue(measurementLabel(_points[i].reading, language))),
              trailing: _readOnly ? null : IconButton(tooltip: strings.workRemovePoint,
                onPressed: _closing ? null : () { _points.removeAt(i); _changed(); },
                icon: const Icon(Icons.delete_outline))),
          if (!_readOnly) ...[
            _field(_volume, strings.workVolume, numeric: true),
            _field(_reading, strings.workSensor, numeric: true),
            OutlinedButton.icon(onPressed: _closing ? null : _addPoint,
              icon: const Icon(Icons.add), label: Text(strings.workAddPoint)),
          ],
          const SizedBox(height: 12),
          CalibrationChart(points: List.of(_points), readingUnit: _readingUnit.text),
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(strings.workChartNotice)),
        ],
        if (_readOnly && widget.initial.kind == WorkKind.installation &&
            widget.onOpenDocuments != null) ...[
          const SizedBox(height: 16),
          AppSectionHeader(title: strings.documentsTitle),
          Text(strings.demoInstallationNextNotice),
          FilledButton.icon(onPressed: () => widget.onOpenDocuments!(widget.initial),
            icon: const Icon(Icons.description_outlined),
            label: Text(strings.demoOpenExistingBast)),
        ],
        if (!_readOnly) ...[
          const SizedBox(height: 16),
          if (issues.isNotEmpty)
            TextButton(onPressed: () => setState(() => _showIssues = !_showIssues),
              child: Text(strings.workReviewIssues)),
          if (_showIssues && issues.isNotEmpty)
            for (final issue in issues)
              Padding(padding: const EdgeInsets.only(bottom: 6),
                child: Text('• ${completionIssueLabel(issue, strings)}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error))),
          OutlinedButton(onPressed: _writing || _saveBlocked || _recovering || _confirming
            ? null : () => _persist(close: true), child: Text(strings.workSaveClose)),
          AppActionButton(label: strings.workComplete, loadingLabel: strings.workSaving,
            loading: _writing, onPressed: _saveBlocked || _recovering || _confirming
              ? null : _confirmCompletion),
          if (_writing) const LinearProgressIndicator(),
        ],
      ]))),
    ),
    );
  }
}
