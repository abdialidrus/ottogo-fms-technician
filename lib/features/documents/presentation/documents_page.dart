import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_empty_state.dart';
import '../../../core/design_system/components/app_error_state.dart';
import '../../../core/design_system/components/app_loading_state.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/components/app_status_badge.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../core/design_system/tokens/app_tokens.dart';
import '../../../l10n/app_formats.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../domain/document_models.dart';
import '../domain/demo_pdf.dart';
import 'demo_pdf_panel.dart';
import 'demo_handover_page.dart';
import '../domain/demo_handover.dart';
import '../domain/demo_installation_review.dart';
import 'demo_installation_card.dart';
import '../domain/document_usecases.dart';
import 'cubit/document_detail_cubit.dart';
import 'cubit/document_list_cubit.dart';

String _category(BastCategory category, AppLocalizations strings) => switch (category) {
  BastCategory.active => strings.documentsActive,
  BastCategory.completed => strings.documentsCompleted,
  BastCategory.review => strings.documentsReview,
};

/// Only the explicit demo composition supplies these use cases.
/// No fallback or repository construction inside presentation.
class DocumentsPage extends StatelessWidget {
  const DocumentsPage({required this.list, required this.detail,
    this.loadPdf, this.pdfRenderer, this.enableDemoHandover = false,
    this.installation, super.key}) : assert((loadPdf == null) == (pdfRenderer == null));
  final bool enableDemoHandover;
  final LoadDemoPdf? loadPdf;
  final DemoPdfRenderer? pdfRenderer;
  final DemoInstallationContext? installation;
  final ListBast list;
  final GetBastDetail detail;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = DocumentListCubit(list);
      unawaited(cubit.refresh());
      return cubit;
    },
    child: _DocumentListPage(detail: detail, loadPdf: loadPdf, pdfRenderer: pdfRenderer,
      enableDemoHandover: enableDemoHandover, installation: installation),
  );
}

class _DocumentListPage extends StatefulWidget {
  const _DocumentListPage({required this.detail, this.loadPdf, this.pdfRenderer,
    required this.enableDemoHandover, this.installation});
  final DemoInstallationContext? installation;
  final bool enableDemoHandover;
  final LoadDemoPdf? loadPdf;
  final DemoPdfRenderer? pdfRenderer;
  final GetBastDetail detail;

  @override
  State<_DocumentListPage> createState() => _DocumentListPageState();
}

class _DocumentListPageState extends State<_DocumentListPage> {
  bool _opening = false;

  Future<void> _open(BastSummary row) async {
    if (_opening || !context.read<DocumentListCubit>().mayOpen(row)) return;
    setState(() => _opening = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => BlocProvider(
          create: (_) {
            final cubit = DocumentDetailCubit(widget.detail, row.id);
            unawaited(cubit.refresh());
            return cubit;
          },
          child: _DocumentDetailPage(loadPdf: widget.loadPdf, pdfRenderer: widget.pdfRenderer,
            enableDemoHandover: widget.enableDemoHandover, installation: widget.installation),
        ),
      ));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final cubit = context.watch<DocumentListCubit>();
    final state = cubit.state;
    return Scaffold(
      appBar: AppBar(title: Text(strings.documentsTitle), actions: [
        IconButton(onPressed: state.loading ? null : cubit.refresh,
          tooltip: strings.refreshLocal, icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(child: AdaptiveContent(child: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: [
          _DemoNotice(strings: strings),
          if (widget.installation case final installation?) ...[
            DemoInstallationCard(installation: installation),
            Text(strings.demoSelectExistingBast),
          ],
          const SizedBox(height: AppTokens.spaceLg),
          TextField(
            key: const ValueKey('documents-search'),
            onChanged: (value) => cubit.filter(query: value),
            maxLength: 128,
            decoration: InputDecoration(labelText: strings.documentsSearch,
              prefixIcon: const Icon(Icons.search)),
          ),
          Wrap(spacing: AppTokens.spaceSm, runSpacing: AppTokens.spaceSm, children: [
            for (final category in BastCategory.values)
              ChoiceChip(
                key: ValueKey(category),
                selected: state.category == category,
                label: Text(strings.documentsFilterCount(_category(category, strings),
                  AppFormats.count(state.count(category), locale))),
                onSelected: state.loaded ? (_) => cubit.filter(category: category) : null,
              ),
          ]),
          const SizedBox(height: AppTokens.spaceLg),
          if (state.loading)
            AppLoadingState(label: strings.documentsLoading)
          else if (!state.loaded)
            AppErrorState(title: strings.documentsLoadFailed,
              message: strings.documentsLoadMessage, retryLabel: strings.retry,
              onRetry: cubit.refresh)
          else if (state.visible.isEmpty)
            AppEmptyState(title: strings.documentsEmpty,
              message: strings.documentsSearch, icon: Icons.inbox_outlined)
          else
            AdaptiveCards(children: [
              for (final row in state.visible)
                Card(child: InkWell(
                  key: ValueKey(row.id),
                  onTap: _opening ? null : () => _open(row),
                  child: Padding(padding: const EdgeInsets.all(AppTokens.spaceLg),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(row.number, style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: AppTokens.spaceSm),
                      _Status(summary: row, strings: strings),
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(row.client),
                      Text(row.site),
                      Text(strings.documentsUnitCount(row.unitCount)),
                    ])),
                )),
            ]),
        ],
      ))),
    );
  }
}

class _DocumentDetailPage extends StatelessWidget {
  const _DocumentDetailPage({this.loadPdf, this.pdfRenderer, required this.enableDemoHandover,
    this.installation});
  final DemoInstallationContext? installation;
  final bool enableDemoHandover;
  final LoadDemoPdf? loadPdf;
  final DemoPdfRenderer? pdfRenderer;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final cubit = context.watch<DocumentDetailCubit>();
    final state = cubit.state;
    final detail = state.detail;
    return Scaffold(
      appBar: AppBar(title: Text(strings.documentsDetail), actions: [
        IconButton(onPressed: state.loading ? null : cubit.refresh,
          tooltip: strings.refreshLocal, icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(child: AdaptiveContent(child: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: [
          _DemoNotice(strings: strings),
          if (installation case final work?) DemoInstallationCard(installation: work),
          const SizedBox(height: AppTokens.spaceLg),
          if (state.loading)
            AppLoadingState(label: strings.documentsLoading)
          else if (detail == null)
            AppErrorState(title: strings.documentsLoadFailed,
              message: strings.documentsLoadMessage, retryLabel: strings.retry,
              onRetry: cubit.refresh)
          else ..._details(detail, strings),
        ],
      ))),
    );
  }

  List<Widget> _details(BastDetail detail, AppLocalizations strings) {
    final bast = detail.bast;
    final fap = detail.technicalFap;
    return [
      AppSectionHeader(title: bast.number),
      _Status(summary: bast.summary, strings: strings),
      const SizedBox(height: AppTokens.spaceSm),
      AppMessage(message: bast.readOnly ? strings.documentsReadOnly : enableDemoHandover ? strings.handoverDraftPreview : strings.documentsDraftReadOnly,
        tone: AppTone.info, icon: Icons.lock_outline),
      if (bast.summary.category == BastCategory.review)
        AppMessage(message: strings.documentsPartial, tone: AppTone.warning, icon: Icons.warning_amber),
      if (enableDemoHandover && DemoHandoverDraft.start(detail).editable)
        _OpenHandover(detail: detail, installation: installation),
      _Facts(rows: [
        (strings.documentsClient, bast.client), (strings.documentsSite, bast.site),
        (strings.documentsService, bast.service), (strings.documentsRevision, bast.revision),
      ]),
      AppSectionHeader(title: strings.documentsVehicles),
      AdaptiveCards(children: [
        for (final vehicle in bast.vehicles)
          Card(child: Padding(padding: const EdgeInsets.all(AppTokens.spaceMd),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(vehicle.model),
              for (final field in TechnicalField.values) ...[
                _Fact(label: _fieldLabel(field, strings),
                  value: vehicle.values[field] ?? strings.documentsMissing),
                if (!bast.readOnly && vehicle.fillCandidates.contains(field))
                  Text(strings.documentsCandidate),
              ],
            ]))),
      ]),
      const SizedBox(height: AppTokens.spaceLg),
      AppSectionHeader(title: strings.documentsSigners),
      for (final signer in bast.signers)
        Card(child: Padding(padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(switch (signer.role) {
              SignerRole.client => strings.documentsPic,
              SignerRole.technician => strings.documentsTechnician,
              SignerRole.additional => strings.documentsExtra,
            }),
            Text(signer.requiredForReview ? strings.documentsRequired : strings.documentsOptional),
            AppStatusBadge(
              label: signer.observation == SignerObservation.recorded
                ? strings.documentsRecorded : strings.documentsNotSigned,
              tone: signer.observation == SignerObservation.recorded ? AppTone.info : AppTone.warning,
              icon: signer.observation == SignerObservation.recorded ? Icons.info_outline : Icons.pending_outlined,
            ),
          ]))),
      _Fact(label: strings.documentsHandover,
        value: bast.handedOver ? strings.documentsHandedOver : strings.documentsNotHandedOver),
      const SizedBox(height: AppTokens.spaceLg),
      AppSectionHeader(title: strings.documentsTechnicalFap),
      if (fap == null)
        AppMessage(message: strings.documentsFapUnavailable, tone: AppTone.warning, icon: Icons.lock_outline)
      else ...[
        AppMessage(message: strings.documentsTechnicalOnly, tone: AppTone.info, icon: Icons.info_outline),
        _Facts(rows: [
          (strings.documentsTechnicalFap, fap.number),
          (strings.documentsRevision, fap.revision),
          (strings.documentsClient, fap.client), (strings.documentsSite, fap.site),
          (strings.documentsService, fap.service),
        ]),
        for (final unit in fap.unitLabels) _Fact(label: strings.documentsUnit, value: unit),
      ],
      const SizedBox(height: AppTokens.spaceLg),
      AppSectionHeader(title: strings.documentsPdf),
      if (loadPdf != null && pdfRenderer != null)
        DemoPdfPanel(key: ObjectKey(detail), detail: detail, load: loadPdf!, renderer: pdfRenderer!)
      else AppMessage(message: strings.documentsPdfPending, tone: AppTone.info, icon: Icons.picture_as_pdf_outlined),
    ];
  }
}

String _fieldLabel(TechnicalField field, AppLocalizations strings) => switch (field) {
  TechnicalField.unit => strings.documentsUnit,
  TechnicalField.engine => strings.documentsEngine,
  TechnicalField.chassis => strings.documentsChassis,
  TechnicalField.meter => strings.documentsMeter,
};

class _DemoNotice extends StatelessWidget {
  const _DemoNotice({required this.strings});
  final AppLocalizations strings;
  @override
  Widget build(BuildContext context) => AppMessage(message: strings.documentsDemoNotice,
    tone: AppTone.info, icon: Icons.science_outlined);
}

class _Status extends StatelessWidget {
  const _Status({required this.summary, required this.strings});
  final BastSummary summary;
  final AppLocalizations strings;
  @override
  Widget build(BuildContext context) => Align(alignment: AlignmentDirectional.centerStart,
    child: AppStatusBadge(
      label: summary.category == BastCategory.review
        ? '${strings.documentsFinalStatus} · ${strings.documentsReview}'
        : summary.status == BastStatus.draft ? strings.documentsDraftStatus : strings.documentsFinalStatus,
      tone: summary.category == BastCategory.review ? AppTone.warning : AppTone.info,
      icon: summary.category == BastCategory.review ? Icons.warning_amber : Icons.description_outlined,
    ));
}

class _Facts extends StatelessWidget {
  const _Facts({required this.rows});
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(AppTokens.spaceMd),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (label, value) in rows) _Fact(label: label, value: value),
    ]),
  ));
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceXs),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: Theme.of(context).textTheme.labelMedium),
      Text(value),
    ]),
  );
}

class _OpenHandover extends StatefulWidget {
  const _OpenHandover({required this.detail, this.installation});
  final BastDetail detail;
  final DemoInstallationContext? installation;
  @override
  State<_OpenHandover> createState() => _OpenHandoverState();
}
class _OpenHandoverState extends State<_OpenHandover> {
  bool _opening = false;
  Future<void> _open() async {
    if (_opening || !identical(context.read<DocumentDetailCubit>().state.detail,widget.detail) ||
        !DemoHandoverDraft.start(widget.detail).editable) return;
    final reviewedDetail = widget.detail;
    setState(() => _opening = true);
    try {
      DemoInstallationReview? selection;
      final installation = widget.installation;
      if (installation != null) {
        final strings = AppLocalizations.of(context);
        final confirmed = await showDialog<bool>(context: context, builder: (context) =>
          AlertDialog(title: Text(strings.demoConfirmBastSelection),
            content: Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(reviewedDetail.bast.number),
                Text(reviewedDetail.bast.revision),
                const SizedBox(height: 8),
                Text(strings.demoBastSelectionNotice),
              ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false),
                child: Text(strings.cancel)),
              FilledButton(onPressed: () => Navigator.pop(context, true),
                child: Text(strings.demoConfirmBastSelection)),
            ]));
        if (!mounted || confirmed != true ||
            !identical(widget.detail, reviewedDetail) ||
            !identical(context.read<DocumentDetailCubit>().state.detail, reviewedDetail) ||
            !DemoHandoverDraft.start(reviewedDetail).editable) return;
        selection = DemoInstallationReview(installation: installation, detail: reviewedDetail);
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DemoHandoverPage(detail: reviewedDetail,
          installationReview: selection)));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: _opening ? null : _open,
    child: Text(widget.installation == null ? AppLocalizations.of(context).handoverOpen
      : AppLocalizations.of(context).demoConfirmBastSelection),
  );
}
