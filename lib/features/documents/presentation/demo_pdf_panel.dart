import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_action_button.dart';
import '../../../core/design_system/components/app_confirmation_dialog.dart';
import '../../../core/design_system/components/app_error_state.dart';
import '../../../core/design_system/components/app_loading_state.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../core/design_system/tokens/app_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/demo_pdf.dart';
import '../domain/document_models.dart';
import 'cubit/demo_pdf_cubit.dart';

/// Explicit demo composition. One cache owner for this exact detail snapshot.
class DemoPdfPanel extends StatelessWidget {
  const DemoPdfPanel({required this.detail, required this.load,
    required this.renderer, super.key});
  final BastDetail detail;
  final LoadDemoPdf load;
  final DemoPdfRenderer renderer;

  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ObjectKey(detail),
    create: (_) => DemoPdfCubit(load, detail),
    child: _PdfActions(detail: detail, renderer: renderer),
  );
}

class _PdfActions extends StatefulWidget {
  const _PdfActions({required this.detail, required this.renderer});
  final BastDetail detail;
  final DemoPdfRenderer renderer;

  @override
  State<_PdfActions> createState() => _PdfActionsState();
}

class _PdfActionsState extends State<_PdfActions>
    with AutomaticKeepAliveClientMixin<_PdfActions> {
  @override
  bool get wantKeepAlive => true;
  bool _opening = false;

  Future<void> _preview(DemoPdf pdf) async {
    final owner = context.read<DemoPdfCubit>();
    if (_opening || owner.state.loading != null ||
        !identical(owner.state.cached[pdf.kind], pdf)) return;
    setState(() => _opening = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DemoPdfViewer(pdf: pdf, renderer: widget.renderer),
      ));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _export(DemoPdf pdf) async {
    final owner = context.read<DemoPdfCubit>();
    if (_opening || owner.state.loading != null ||
        !identical(owner.state.cached[pdf.kind], pdf)) return;
    final strings = AppLocalizations.of(context);
    setState(() => _opening = true);
    try {
      final accepted = await showAppConfirmationDialog(context: context,
        title: strings.demoPdfExportConfirm, message: strings.demoPdfExportBody,
        cancelLabel: strings.cancel, confirmLabel: strings.demoPdfExport);
      if (!mounted || !accepted || owner.isClosed ||
          !identical(owner.state.cached[pdf.kind], pdf)) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).demoPdfExported),
      ));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    super.build(context);
    final cubit = context.watch<DemoPdfCubit>();
    final state = cubit.state;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppMessage(message: strings.demoPdfCacheNotice, tone: AppTone.info,
        icon: Icons.info_outline),
      if (state.failure != null)
        AppMessage(message: strings.demoPdfFailed, tone: AppTone.warning,
          icon: Icons.warning_amber, announce: true),
      for (final kind in [DemoPdfKind.bast,
        if (widget.detail.technicalFap != null) DemoPdfKind.technicalFap])
        Card(child: Padding(padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(kind == DemoPdfKind.bast ? strings.demoPdfBast : strings.demoPdfFap,
              style: Theme.of(context).textTheme.titleMedium),
            Text(state.cached.containsKey(kind) ? strings.demoPdfCached : strings.demoPdfUncached),
            const SizedBox(height: AppTokens.spaceSm),
            if (state.cached[kind] case final pdf?) ...[
              AppActionButton(label: strings.demoPdfPreview, loadingLabel: strings.demoPdfPreview,
                icon: Icons.picture_as_pdf_outlined,
                onPressed: _opening || state.loading != null ? null : () => _preview(pdf)),
              TextButton(onPressed: _opening || state.loading != null ? null : () => _export(pdf),
                child: Text(strings.demoPdfExport)),
            ] else
              AppActionButton(label: strings.demoPdfSave, loadingLabel: strings.demoPdfSaving,
                icon: Icons.download_outlined, loading: state.loading == kind,
                onPressed: _opening || state.loading != null ? null : () => cubit.cache(kind)),
          ]))),
      if (state.cached.isNotEmpty)
        TextButton(onPressed: _opening || state.loading != null ? null : cubit.clear,
          child: Text(strings.demoPdfClear)),
    ]);
  }
}

class DemoPdfViewer extends StatelessWidget {
  const DemoPdfViewer({required this.pdf, required this.renderer, super.key});
  final DemoPdf pdf;
  final DemoPdfRenderer renderer;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = DemoPdfViewerCubit(renderer, pdf);
      unawaited(cubit.showPage(1));
      return cubit;
    },
    child: _ViewerPage(number: pdf.number),
  );
}

class _ViewerPage extends StatelessWidget {
  const _ViewerPage({required this.number});
  final String number;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final cubit = context.watch<DemoPdfViewerCubit>();
    final state = cubit.state;
    final image = state.image;
    return Scaffold(
      appBar: AppBar(title: Text(number)),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.all(AppTokens.spaceSm),
          child: Text(strings.demoPdfZoom, textAlign: TextAlign.center)),
        if (image != null) Wrap(
          alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(tooltip: strings.demoPdfPrevious,
              onPressed: image.page > 1 ? () => cubit.showPage(image.page - 1) : null,
              icon: const Icon(Icons.chevron_left)),
            Text(strings.demoPdfPage(image.page, image.totalPages)),
            IconButton(tooltip: strings.demoPdfNext,
              onPressed: image.page < image.totalPages ? () => cubit.showPage(image.page + 1) : null,
              icon: const Icon(Icons.chevron_right)),
          ],
        ),
        Expanded(child: state.loading
          ? Center(child: SingleChildScrollView(child: AppLoadingState(label: strings.demoPdfRenderLoading)))
          : image == null
            ? Center(child: SingleChildScrollView(child: AppErrorState(
                title: strings.demoPdfFailed, message: strings.documentsLoadMessage,
                retryLabel: strings.retry, onRetry: () => cubit.showPage(1))))
            : InteractiveViewer(
                key: ValueKey(image.page), minScale: 1, maxScale: 4,
                child: Center(child: Image.memory(image.copyBytes(), fit: BoxFit.contain,
                  semanticLabel: strings.demoPdfPage(image.page, image.totalPages),
                  errorBuilder: (_, _, _) => Center(child: Text(strings.demoPdfFailed)))),
              )),
      ])),
    );
  }
}
