import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../app/router/routed_app.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/app_formats.dart';
import '../l10n/locked_reason.dart';
import '../core/design_system/components/app_action_button.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_loading_state.dart';
import '../core/design_system/components/app_error_state.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/components/app_empty_state.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import '../core/design_system/theme/app_theme.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/bloc/demo_work_bloc.dart';
import '../features/work_sessions/domain/demo_work_repository.dart';
import '../features/documents/domain/demo_installation_review.dart';
import '../features/settings/presentation/cubit/preview_preferences_cubit.dart';
import '../features/settings/presentation/preview_settings_page.dart';
import '../features/work_sessions/presentation/bloc/demo_work_state.dart';
import '../features/work_sessions/presentation/work_failure_message.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';
import 'work_editor.dart';
import 'scanner_screen.dart';
import 'inventory_screen.dart';
import '../domain/inventory.dart';
import '../features/inventory/presentation/cubit/inventory_cubit.dart';
import 'scan_resolution_screen.dart';
import 'sync_center.dart';
import 'activity_screen.dart';
import 'adaptive_layout.dart';

/// Compatibility helper for existing widget fixtures.
ThemeData technicianTheme() => AppTheme.light;

class LockedApp extends StatelessWidget {
  const LockedApp({super.key, this.reason = LockedReason.defaultLock, this.message});

  final LockedReason reason;
  /// Optional caller-localized override, retained for existing fixtures.
  final String? message;

  @override
  Widget build(BuildContext context) => RoutedApp(
    title: 'FMS Technician',
    localizedTitle: (strings) => strings.appTitle,
    theme: AppTheme.light, darkTheme: AppTheme.dark,
    home: Builder(builder: (context) {
      final strings = AppLocalizations.of(context);
      return Scaffold(
        appBar: AppBar(title: Text(strings.appTitle)),
        body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text(message ?? lockedReasonMessage(strings, reason)),
          ]))),
      );
    }),
  );
}

class TechnicianApp extends StatelessWidget {
  const TechnicianApp({super.key, this.documentsBuilder, this.fuelDemoBuilder, this.vehicleToolsBuilder,
    this.vehicleActionsBuilder, this.installationDocumentsBuilder, this.masterReferencesBuilder, this.vehicleBrowserBuilder, this.gpsBrowserBuilder});
  final Widget Function(BuildContext, String?)? gpsBrowserBuilder;
  final WidgetBuilder? vehicleBrowserBuilder;
  final WidgetBuilder? masterReferencesBuilder;
  final WidgetBuilder? documentsBuilder;
  final WidgetBuilder? fuelDemoBuilder;
  final WidgetBuilder? vehicleToolsBuilder;
  final Widget? Function(BuildContext, InventoryEntry)? vehicleActionsBuilder;
  final Widget Function(BuildContext, DemoInstallationContext)? installationDocumentsBuilder;
  @override
  Widget build(BuildContext context) {
    final home = TechnicianShell(documentsBuilder: documentsBuilder,
      fuelDemoBuilder: fuelDemoBuilder, vehicleToolsBuilder: vehicleToolsBuilder,
      vehicleActionsBuilder: vehicleActionsBuilder,
      installationDocumentsBuilder: installationDocumentsBuilder,
      masterReferencesBuilder: masterReferencesBuilder,
      vehicleBrowserBuilder: vehicleBrowserBuilder,
      gpsBrowserBuilder: gpsBrowserBuilder,
      settingsBuilder: (_) => const PreviewSettingsPage());
    return BlocProvider(
      create: (_) => PreviewPreferencesCubit(),
      child: BlocBuilder<PreviewPreferencesCubit, PreviewPreferences>(
        builder: (context, preferences) => RoutedApp(
          title: 'FMS Technician', localizedTitle: (strings) => strings.appTitle,
          theme: AppTheme.light, darkTheme: AppTheme.dark,
          themeMode: preferences.theme, locale: preferences.locale,
          home: home,
        ),
      ),
    );
  }
}

class TechnicianShell extends StatefulWidget {
  const TechnicianShell({super.key, this.documentsBuilder, this.fuelDemoBuilder, this.vehicleToolsBuilder,
    this.vehicleActionsBuilder, this.installationDocumentsBuilder, this.settingsBuilder,
    this.masterReferencesBuilder, this.vehicleBrowserBuilder, this.gpsBrowserBuilder});
  final Widget Function(BuildContext, String?)? gpsBrowserBuilder;
  final WidgetBuilder? vehicleBrowserBuilder;
  final WidgetBuilder? masterReferencesBuilder;
  final WidgetBuilder? settingsBuilder;
  final WidgetBuilder? documentsBuilder;
  final WidgetBuilder? fuelDemoBuilder;
  final WidgetBuilder? vehicleToolsBuilder;
  final Widget? Function(BuildContext, InventoryEntry)? vehicleActionsBuilder;
  final Widget Function(BuildContext, DemoInstallationContext)? installationDocumentsBuilder;
  @override
  State<TechnicianShell> createState() => _TechnicianShellState();
}

class _TechnicianShellState extends State<TechnicianShell> {
  int tab = 0;
  WorkState? _activityState;
  int _activityEpoch = 0;

  void _navigate(int value, {WorkState? activityState}) {
    setState(() {
      if (value == 3 && (tab != 3 || activityState != _activityState)) {
        _activityState = activityState;
        _activityEpoch++;
      }
      tab = value;
    });
    if (value == 4) {
      final bloc = context.read<DemoWorkBloc>();
      if (!bloc.state.busy) unawaited(bloc.refresh());
    }
  }
  bool _scanActive = false;
  bool _documentsActive = false;
  bool _fuelDemoActive = false;
  bool _vehicleToolsActive = false;
  bool _inventoryWorkActive = false;
  bool _settingsActive = false;
  bool _masterReferencesActive = false;
  bool _vehicleBrowserActive = false;
  bool _gpsBrowserActive = false;

  Future<void> _openGpsBrowser() async {
    final builder = widget.gpsBrowserBuilder;
    if (builder == null || _gpsBrowserActive || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => _gpsBrowserActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) => builder(context, null)));
    } finally {
      if (mounted) setState(() => _gpsBrowserActive = false);
    }
  }

  Future<void> _openVehicleBrowser() async {
    final builder = widget.vehicleBrowserBuilder;
    if (builder == null || _vehicleBrowserActive || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => _vehicleBrowserActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      if (mounted) setState(() => _vehicleBrowserActive = false);
    }
  }

  Future<void> _openMasterReferences() async {
    final builder = widget.masterReferencesBuilder;
    if (builder == null || _masterReferencesActive || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => _masterReferencesActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      if (mounted) setState(() => _masterReferencesActive = false);
    }
  }

  Future<void> _openSettings() async {
    final builder = widget.settingsBuilder;
    if (builder == null || _settingsActive || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => _settingsActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      if (mounted) setState(() => _settingsActive = false);
    }
  }

  Future<void> _startInventoryWork(InventoryEntry entry, WorkKind kind) async {
    if (_inventoryWorkActive || !context.read<DemoWorkBloc>().state.canOpen) return;
    final state = context.read<InventoryCubit>().state;
    if (!state.canSelect ||
        !state.entries.any((e) => e.id == entry.id && e.kind == entry.kind &&
          e.identifier == entry.identifier && e.site == entry.site)) return;
    _inventoryWorkActive = true;
    try {
      final now = DateTime.now().toUtc();
      final reference = InventoryReference(id: entry.id,
        identifier: entry.identifier, site: entry.site);
      final isVehicle = entry.kind == InventoryKind.vehicle;
      await _open(WorkSession(id: const Uuid().v4(), kind: kind,
        createdAt: now, updatedAt: now,
        unit: isVehicle ? entry.identifier : '',
        device: isVehicle ? '' : entry.identifier,
        vehicleReference: isVehicle ? reference : null,
        deviceReference: isVehicle ? null : reference, structured: true));
    } finally {
      _inventoryWorkActive = false;
    }
  }

  Future<void> _openVehicleTools() async {
    final builder = widget.vehicleToolsBuilder;
    if (builder == null || _vehicleToolsActive || _fuelDemoActive || _documentsActive || _scanActive) return;
    setState(() => _vehicleToolsActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      if (mounted) setState(() => _vehicleToolsActive = false);
    }
  }

  Future<void> _openFuelDemo() async {
    final builder = widget.fuelDemoBuilder;
    if (builder == null || _vehicleToolsActive || _fuelDemoActive || _documentsActive || _scanActive) return;
    setState(() => _fuelDemoActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      if (mounted) {
        setState(() => _fuelDemoActive = false);
        if (tab == 4) {
          final bloc = context.read<DemoWorkBloc>();
          if (!bloc.state.busy) unawaited(bloc.refresh());
        }
      }
    }
  }

  Future<void> _openDocuments() async {
    final builder = widget.documentsBuilder;
    if (builder == null || _vehicleToolsActive || _documentsActive || _scanActive || _fuelDemoActive) return;
    setState(() => _documentsActive = true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      if (mounted) setState(() => _documentsActive = false);
    }
  }

  WorkSession? _currentInstallation(String id, int revision) {
    final state = context.read<DemoWorkBloc>().state;
    if (!state.canOpen) return null;
    final matches = state.sessions.where((s) => s.id == id &&
      s.revision == revision && s.kind == WorkKind.installation &&
      s.state == WorkState.completedLocally).toList();
    return matches.length == 1 ? matches.single : null;
  }

  Future<void> _openInstallationDocuments(WorkSession session) async {
    final builder = widget.installationDocumentsBuilder;
    if (builder == null || _documentsActive) return;
    final current = _currentInstallation(session.id, session.revision);
    if (current == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).demoInstallationRefresh)));
      return;
    }
    setState(() => _documentsActive = true);
    try {
      final installation = DemoInstallationContext.fromCompleted(current);
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => builder(context, installation)));
    } finally {
      if (mounted) setState(() => _documentsActive = false);
    }
  }

  bool _workEditorActive = false;

  Future<void> _open(WorkSession session) async {
    if (_workEditorActive || !context.read<DemoWorkBloc>().state.canOpen) return;
    _workEditorActive = true;
    try {
      await _openWorkEditor(session);
    } finally {
      _workEditorActive = false;
    }
  }

  Future<void> _openWorkEditor(WorkSession session) async {
    LocalWorkReceipt? completion;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WorkEditor(initial: session,
        onCompleted: (receipt) => completion = receipt,
        onOpenDocuments: widget.installationDocumentsBuilder == null
          ? null : _openInstallationDocuments),
    ));
    final receipt = completion;
    if (!mounted || widget.installationDocumentsBuilder == null ||
        session.kind != WorkKind.installation || receipt == null ||
        !receipt.completedLocally || receipt.refreshFailure != null) return;
    final current = _currentInstallation(session.id, receipt.revision);
    if (current == null) return;
    final strings = AppLocalizations.of(context);
    final proceed = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: Text(strings.localCompleted),
        content: Text(strings.demoInstallationNextNotice),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true),
            child: Text(strings.demoOpenExistingBast)),
        ]));
    if (!mounted || proceed != true) return;
    await _openInstallationDocuments(current);
  }

  Future<void> _start(WorkKind kind, {String device = '', InventoryReference? reference}) async {
    final now = DateTime.now().toUtc();
    await _open(WorkSession(id: const Uuid().v4(), kind: kind,
      createdAt: now, updatedAt: now, device: device, deviceReference: reference, structured: true));
  }

  Future<void> _scan() async {
    if (_scanActive || _documentsActive || _fuelDemoActive || _vehicleToolsActive || !context.read<DemoWorkBloc>().state.canOpen) return;
    setState(() => _scanActive = true);
    try {
      final value = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ScannerScreen()));
      if (!mounted || value == null) return;
      final inventory = context.read<InventoryCubit>();
      if (!inventory.state.canSelect) await inventory.refresh();
      if (!mounted) return;
      final selection = await Navigator.of(context).push<ScanSelection>(
        MaterialPageRoute(builder: (_) => ScanResolutionScreen(identifier: value,
          gpsReviewBuilder: widget.gpsBrowserBuilder)));
      if (!mounted || selection == null) return;
      final entry = selection.entry;
      if (!context.read<DemoWorkBloc>().state.canOpen ||
          (entry != null && (!inventory.state.canSelect || inventory.isClosed ||
            !identical(inventory.state, selection.snapshot)))) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context).scanStale),
        ));
        return;
      }
      await _start(selection.kind, device: entry?.identifier ?? value,
        reference: entry == null ? null : InventoryReference(
          id: entry.id, identifier: entry.identifier, site: entry.site));
    } finally {
      if (mounted) setState(() => _scanActive = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final bloc = context.watch<DemoWorkBloc>();
    final state = bloc.state;
    final inventoryTab = state.loaded && (tab == 1 || tab == 2);
    final inventory = inventoryTab ? context.watch<InventoryCubit>() : null;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(builder: (context, constraints) {
      final availableHeight = constraints.maxHeight - MediaQuery.viewInsetsOf(context).bottom;
      final rail = TechnicianLayout.useRail(constraints.maxWidth, availableHeight, textScale);
      final labels = [strings.navHome, strings.navVehicles, strings.navDevices, strings.navActivity, strings.navSync];
      const icons = [Icons.home_outlined, Icons.local_shipping_outlined, Icons.sensors,
        Icons.assignment_outlined, Icons.sync];
      final page = !state.loaded
        ? Center(child: SingleChildScrollView(child: state.busy
            ? AppLoadingState(label: strings.loadingLocal)
            : AppErrorState(title: strings.localLoadFailed,
                message: state.failure == null ? strings.workFailureGeneric : workFailureMessage(state.failure!, strings: strings),
                retryLabel: strings.retry, onRetry: bloc.refresh)))
        : switch (tab) {
          0 => _home(state),
          1 => InventoryScreen(kind: InventoryKind.vehicle,
            onBrowseFleet: widget.vehicleBrowserBuilder == null ? null : _openVehicleBrowser,
            vehicleActionsBuilder: widget.vehicleActionsBuilder, onStartWork: _startInventoryWork),
          2 => InventoryScreen(kind: InventoryKind.device,
            onBrowseGps: widget.gpsBrowserBuilder == null ? null : _openGpsBrowser,
            vehicleActionsBuilder: widget.vehicleActionsBuilder, onStartWork: _startInventoryWork),
          3 => ActivityScreen(key: ValueKey(_activityEpoch), sessions: state.sessions,
            busy: !state.canOpen, onOpen: _open, initialState: _activityState),
          _ => SyncCenter(operations: state.pending, sessions: state.sessions,
            onOpen: _open, busy: !state.canOpen, stale: state.stale,
            fuelDrafts: state.snapshot?.fuelDrafts,
            onOpenFuel: widget.fuelDemoBuilder == null ? null : _openFuelDemo,
            onOpenCompleted: () => _navigate(3, activityState: WorkState.completedLocally)),
        };
      return Scaffold(
        appBar: AppBar(title: Text(strings.demoPageTitle([strings.appTitle, strings.navVehicles, strings.pageDevices, strings.navActivity, strings.pageSync][tab])),
          actions: [
            IconButton(tooltip: inventoryTab ? strings.refreshInventory : strings.refreshLocal,
              onPressed: inventory == null
                ? (state.busy ? null : bloc.refresh)
                : (inventory.state.busy ? null : inventory.refresh),
              icon: const Icon(Icons.refresh)),
            if (widget.settingsBuilder != null)
              IconButton(tooltip: strings.settingsTitle,
                onPressed: _settingsActive ? null : _openSettings,
                icon: const Icon(Icons.settings_outlined)),
          ]),
        body: SafeArea(child: Row(children: [
          // Keep the content subtree in the same slot across width changes.
          rail ? NavigationRail(
            selectedIndex: tab, labelType: NavigationRailLabelType.all,
            onDestinationSelected: (value) => _navigate(value),
            destinations: [for (var i = 0; i < labels.length; i++)
              NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i]))],
          ) : const SizedBox.shrink(),
          if (rail) const VerticalDivider(width: 1) else const SizedBox.shrink(),
          Expanded(child: AdaptiveContent(child: Column(children: [
              // Every shell app bar identifies demo mode. The full notice
              // lives in the scrollable dashboard, not a fixed-height banner.
              if (state.busy) const LinearProgressIndicator(),
              if (state.loaded && state.failure != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
                child: AppMessage(message: workFailureMessage(state.failure!, afterCommit: state.committedRefreshFailed, strings: strings),
                  tone: AppTone.warning, icon: Icons.warning_amber, announce: true)),
              Expanded(child: page),
            ]))),
        ])),
        bottomNavigationBar: rail ? null : NavigationBar(selectedIndex: tab,
          labelBehavior: textScale > 1.5 ? NavigationDestinationLabelBehavior.alwaysHide :
            constraints.maxWidth < 360 ? NavigationDestinationLabelBehavior.onlyShowSelected :
              NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (value) => _navigate(value),
          destinations: [for (var i = 0; i < labels.length; i++)
            NavigationDestination(icon: Icon(icons[i]), label: labels[i])]),
      );
    });
  }

  Widget _home(DemoWorkState state) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final drafts = state.sessions.where((s) => s.state == WorkState.draft).toList()
      ..sort((a, b) {
        final order = b.updatedAt.compareTo(a.updatedAt);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
    final completed = state.sessions.where((s) => s.state == WorkState.completedLocally).length;
    final routeBusy = _scanActive || _documentsActive || _fuelDemoActive ||
      _vehicleToolsActive || _settingsActive || _inventoryWorkActive || _masterReferencesActive || _vehicleBrowserActive || _gpsBrowserActive;
    final workEnabled = state.canOpen && !routeBusy;
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppMessage(message: '${strings.demoBannerTitle}\n${strings.demoBannerBody}',
        tone: AppTone.info, icon: Icons.science_outlined),
      const SizedBox(height: 16),
      AppSectionHeader(title: strings.startWork),
      const SizedBox(height: 8),
      AppActionButton(label: strings.scanDevice, loadingLabel: strings.scanDevice,
        onPressed: workEnabled ? _scan : null, icon: Icons.qr_code_scanner),
      const SizedBox(height: 8),
      AdaptiveCards(children: [
        for (final kind in WorkKind.values)
          Card(child: ListTile(leading: Icon(kindIcon(kind)),
            title: Text(kindLabel(kind, strings: strings)),
            subtitle: Text(strings.createLocalSession),
            trailing: const Icon(Icons.chevron_right),
            onTap: workEnabled ? () => _start(kind) : null)),
      ]),
      const SizedBox(height: 16),
      AppSectionHeader(title: strings.resumeWork),
      if (drafts.isEmpty)
        AppEmptyState(title: strings.noDrafts, message: strings.createLocalSession,
          icon: Icons.inbox_outlined),
      for (final session in drafts.take(3)) _tile(session, !workEnabled, strings),
      if (drafts.length > 3)
        TextButton(onPressed: workEnabled ? () => _navigate(3, activityState: WorkState.draft) : null,
          child: Text(strings.workViewAllDrafts)),
      const SizedBox(height: 16),
      AppSectionHeader(title: strings.settingsWorkspaceTools),
      AdaptiveCards(children: [
        if (widget.gpsBrowserBuilder != null)
          Card(child: ListTile(leading: const Icon(Icons.sensors),
            title: Text(strings.gpsBrowse), subtitle: Text(strings.gpsBrowseDashboard),
            trailing: const Icon(Icons.chevron_right), onTap: routeBusy ? null : _openGpsBrowser)),
        if (widget.vehicleBrowserBuilder != null)
          Card(child: ListTile(leading: const Icon(Icons.local_shipping_outlined),
            title: Text(strings.vehicleBrowse), subtitle: Text(strings.vehicleBrowseDashboard),
            trailing: const Icon(Icons.chevron_right), onTap: routeBusy ? null : _openVehicleBrowser)),
        if (widget.masterReferencesBuilder != null)
          Card(child: ListTile(leading: const Icon(Icons.library_books_outlined),
            title: Text(strings.masterReferences), subtitle: Text(strings.masterDashboard),
            trailing: const Icon(Icons.chevron_right),
            onTap: routeBusy ? null : _openMasterReferences)),
        if (widget.documentsBuilder != null)
          Card(child: ListTile(leading: const Icon(Icons.description_outlined),
            title: Text(strings.documentsTitle), subtitle: Text(strings.documentsDashboard),
            trailing: const Icon(Icons.chevron_right),
            onTap: routeBusy ? null : _openDocuments)),
        if (widget.fuelDemoBuilder != null)
          Card(child: ListTile(leading: const Icon(Icons.local_gas_station_outlined),
            title: Text(strings.fuelHeading), subtitle: Text(strings.demoFuelDashboard),
            trailing: const Icon(Icons.chevron_right),
            onTap: routeBusy ? null : _openFuelDemo)),
        if (widget.vehicleToolsBuilder != null)
          Card(child: ListTile(leading: const Icon(Icons.build_outlined),
            title: Text(strings.demoVehicleTools), subtitle: Text(strings.demoVehicleToolsDashboard),
            trailing: const Icon(Icons.chevron_right),
            onTap: routeBusy ? null : _openVehicleTools)),
      ]),
      const SizedBox(height: 16),
      AppSectionHeader(title: strings.workDashboardStats),
      Text(state.stale ? strings.workDashboardStale : strings.workDashboardNotice),
      AdaptiveCards(children: [
        _stat(strings.localDraft, drafts.length, Icons.edit_outlined, locale,
          workEnabled ? () => _navigate(3, activityState: WorkState.draft) : null),
        _stat(strings.localCompleted, completed, Icons.check_circle_outline, locale,
          workEnabled ? () => _navigate(3, activityState: WorkState.completedLocally) : null),
      ]),
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
        for (final kind in WorkKind.values)
          ListTile(leading: Icon(kindIcon(kind)), title: Text(kindLabel(kind, strings: strings)),
            trailing: Text(AppFormats.count(state.sessions.where((session) => session.kind == kind).length, locale))),
      ]))),
    ]);
  }

  Widget _stat(String label, int value, IconData icon, Locale locale, VoidCallback? onTap) =>
    Card(child: ListTile(leading: Icon(icon), title: Text(AppFormats.count(value, locale)),
      subtitle: Text(label), trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap));

  Widget _tile(WorkSession session, bool busy, AppLocalizations strings) => Card(child: ListTile(
    leading: Icon(kindIcon(session.kind)),
    title: Text(strings.workTileTitle(kindLabel(session.kind, strings: strings), session.unit.isEmpty ? strings.noUnit : session.unit)),
    subtitle: Text('${session.state == WorkState.draft ? strings.localDraft : strings.localCompleted}\n${strings.updatedUtc(AppFormats.dateTime(session.updatedAt.toUtc(), Localizations.localeOf(context)))}'),
    trailing: const Icon(Icons.chevron_right),
    onTap: busy ? null : () => _open(session),
  ));

}
