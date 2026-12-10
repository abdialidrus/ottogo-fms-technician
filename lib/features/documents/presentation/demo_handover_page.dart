import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_action_button.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../core/domain/result/result.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../../../presentation/demo_temporary_exit_guard.dart';
import '../domain/demo_handover.dart';
import '../domain/demo_installation_review.dart';
import 'demo_installation_card.dart';
import '../domain/document_models.dart';
import 'cubit/demo_handover_cubit.dart';
import 'demo_signature_canvas.dart';

class DemoHandoverPage extends StatelessWidget {
  const DemoHandoverPage({required this.detail, this.elapsedForTest,
    this.installationReview, super.key});
  final DemoInstallationReview? installationReview;
  /// Optional deterministic monotonic clock for synthetic widget fixtures only.
  final Duration Function()? elapsedForTest;
  final BastDetail detail;
  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ObjectKey(detail),
    create: (_) => DemoHandoverCubit(detail, installationReview: installationReview),
    child: _HandoverEditor(elapsedForTest: elapsedForTest),
  );
}

class _HandoverEditor extends StatefulWidget {
  const _HandoverEditor({this.elapsedForTest});
  final Duration Function()? elapsedForTest;
  @override
  State<_HandoverEditor> createState() => _HandoverEditorState();
}

class _HandoverEditorState extends State<_HandoverEditor> with WidgetsBindingObserver {
  final _clock = Stopwatch()..start();
  late final _gate = DemoReviewGate(widget.elapsedForTest ?? () => _clock.elapsed);
  DemoHandoverDraft? _reviewed;
  Timer? _ticks;
  bool _capturing = false;
  int _lifecycleEpoch = 0;

  bool get _foreground => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _current => mounted && ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribe to route-current changes in addition to the countdown tick.
    if (ModalRoute.isCurrentOf(context) != true && _reviewed != null) {
      _resetReview();
    }
  }

  void _resetReview() {
    _gate.invalidate();
    _ticks?.cancel();
    _ticks = null;
    _reviewed = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    _lifecycleEpoch++;
    if (mounted) setState(_resetReview);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resetReview();
    _clock.stop();
    super.dispose();
  }

  void _begin(DemoHandoverDraft draft) {
    if (!_foreground || !_current || _capturing || _reviewed != null) return;
    if (!identical(context.read<DemoHandoverCubit>().state.draft,draft) || !_gate.begin(draft)) return;
    setState(() => _reviewed = draft);
    _ticks = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      if (!_foreground || !_current ||
          !identical(context.read<DemoHandoverCubit>().state.draft, _reviewed)) {
        setState(_resetReview);
        return;
      }
      setState(() {});
    });
  }

  void _confirm() {
    final reviewed = _reviewed;
    if (!_foreground || !_current || reviewed == null) return;
    final cubit = context.read<DemoHandoverCubit>();
    if (!identical(cubit.state.draft, reviewed)) {
      setState(_resetReview);
      return;
    }
    final result = _gate.confirm(reviewed);
    if (result case Ok<DemoFinalizationIntent>(:final value)) {
      cubit.accept(value);
      setState(_resetReview);
    }
  }

  Future<void> _capture(DemoHandoverDraft draft, SignerSlot slot) async {
    if (_capturing || _reviewed != null || !_foreground || !_current ||
        !draft.mayCapture(slot)) return;
    final epoch = _lifecycleEpoch;
    final owner = context.read<DemoHandoverCubit>();
    setState(() => _capturing = true);
    try {
      final sample = await showDemoStrokeCanvas(context);
      if (!mounted || !_foreground || !_current || epoch != _lifecycleEpoch ||
          owner.isClosed || sample == null) return;
      owner.capture(draft, slot, sample);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final cubit = context.watch<DemoHandoverCubit>();
    final state = cubit.state;
    final draft = state.draft;
    final bast = draft.bast;
    final locked = _reviewed != null || _capturing || state.intent != null || !draft.editable;
    final reviewed = _reviewed;
    final remaining = reviewed == null ? DemoReviewGate.minimum : _gate.remaining(reviewed);
    final seconds = (remaining.inMilliseconds + 999) ~/ 1000;
    return DemoTemporaryExitGuard(
      hasChanges: draft.fills.isNotEmpty || draft.captures.isNotEmpty ||
        draft.installation || draft.handover || draft.note || state.intent != null,
      busy: _capturing,
      notice: strings.demoHandoverExitNotice,
      child: Scaffold(
      appBar: AppBar(title: Text(strings.handoverDemoTitle)),
      body: SafeArea(child: AdaptiveContent(child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppMessage(message: strings.handoverDemoNotice, tone: AppTone.warning,
            icon: Icons.science_outlined),
          if (draft.installationReview case final review?)
            DemoInstallationCard(installation: review.installation, review: review),
          AppSectionHeader(title: bast.number, supportingText: bast.revision),
          Text(bast.client), Text(bast.site), Text(bast.service),
          if (draft.detail.technicalFap case final fap?) Text(fap.number),
          const SizedBox(height: 16),
          AppSectionHeader(title: strings.documentsVehicles),
          AppMessage(message: strings.handoverFillNotice, tone: AppTone.info, icon: Icons.info_outline),
          if (draft.hasRecordedSignature) Text(strings.handoverExistingLock),
          for (final row in bast.vehicles)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(row.model),
                for (final field in TechnicalField.values) ...[
                  Text(_field(field, strings), style: Theme.of(context).textTheme.labelLarge),
                  Text(draft.fills[(row.id, field)] ?? row.values[field] ?? strings.documentsMissing),
                  if (draft.mayFill(row, field) && !draft.fills.containsKey((row.id,field)))
                    TextButton(onPressed: locked ? null : () => cubit.fill(row, field),
                      child: Text(strings.handoverFill)),
                  if (field == TechnicalField.meter && row.values[field] == null)
                    Text(strings.handoverMeterDeferred),
                ],
              ],
            ))),
          AppSectionHeader(title: strings.documentsSigners),
          for (final slot in bast.signers)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_role(slot.role, strings)),
                Text(slot.requiredForReview ? strings.documentsRequired : strings.documentsOptional),
                Text(slot.observation == SignerObservation.recorded ? strings.documentsRecorded :
                  draft.signed(slot) ? strings.handoverCaptured : strings.documentsNotSigned),
                if (draft.mayCapture(slot))
                  AppActionButton(label: strings.handoverCapture, loadingLabel: strings.handoverCapture,
                    onPressed: locked ? null : () => _capture(draft, slot), icon: Icons.draw_outlined),
                if (draft.captures.containsKey(slot.id))
                  TextButton(onPressed: locked ? null : () => cubit.clearCapture(slot),
                    child: Text(strings.handoverClearCapture)),
              ],
            ))),
          Text(strings.handoverWetDisabled),
          AppSectionHeader(title: strings.documentsHandover),
          CheckboxListTile(value: draft.installation, title: Text(strings.handoverInstallCheck),
            onChanged: locked ? null : (v) => cubit.acknowledge(installation: v == true,
              handover: v == true && draft.handover, note: draft.note)),
          CheckboxListTile(value: draft.handover, title: Text(strings.handoverCheck),
            onChanged: locked || !draft.installation ? null : (v) => cubit.acknowledge(
              installation: draft.installation, handover: v == true, note: draft.note)),
          CheckboxListTile(value: draft.note, title: Text(strings.handoverNote),
            onChanged: locked ? null : (v) => cubit.acknowledge(
              installation: draft.installation, handover: draft.handover, note: v == true)),
          if (state.failure != null)
            AppMessage(message: strings.handoverRejected, tone: AppTone.warning, icon: Icons.warning_amber),
          if (state.intent != null)
            AppMessage(message: strings.handoverIntentReady, tone: AppTone.info,
              icon: Icons.check_circle_outline, announce: true)
          else ...[
            AppSectionHeader(title: strings.handoverReview),
            Text(strings.handoverReviewNotice),
            for (final block in draft.blockers) Text(_block(block,strings)),
            if (reviewed == null)
              AppActionButton(label: strings.handoverReview, loadingLabel: strings.handoverReview,
                onPressed: locked || draft.blockers.isNotEmpty ? null : () => _begin(draft))
            else ...[
              Text(strings.handoverWait(seconds)),
              AppActionButton(label: strings.handoverConfirm, loadingLabel: strings.handoverConfirm,
                onPressed: _foreground && _current && remaining == Duration.zero && identical(reviewed,draft) ? _confirm : null),
              TextButton(onPressed: () => setState(_resetReview), child: Text(strings.handoverCancelReview)),
            ],
          ],
        ],
      ))),
    ));
  }
}

String _role(SignerRole role, AppLocalizations s) => switch (role) {
  SignerRole.client => s.documentsPic,
  SignerRole.technician => s.documentsTechnician,
  SignerRole.additional => s.documentsExtra,
};
String _field(TechnicalField field, AppLocalizations s) => switch (field) {
  TechnicalField.unit => s.documentsUnit,
  TechnicalField.engine => s.documentsEngine,
  TechnicalField.chassis => s.documentsChassis,
  TechnicalField.meter => s.documentsMeter,
};
String _block(DemoHandoverBlock block, AppLocalizations s) => switch (block) {
  DemoHandoverBlock.readOnly => s.handoverBlockReadOnly,
  DemoHandoverBlock.missingParent => s.handoverBlockParent,
  DemoHandoverBlock.missingSignature => s.handoverBlockSignature,
  DemoHandoverBlock.missingInstallation => s.handoverBlockInstall,
  DemoHandoverBlock.missingHandover => s.handoverBlockHandover,
  DemoHandoverBlock.missingTechnicalField => s.handoverBlockField,
};
