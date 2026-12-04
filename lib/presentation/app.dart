import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../app/router/routed_app.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locked_reason.dart';
import '../core/design_system/theme/app_theme.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/bloc/demo_work_bloc.dart';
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
  const TechnicianApp({super.key});
  @override
  Widget build(BuildContext context) => RoutedApp(
    title: 'FMS Technician', localizedTitle: (strings) => strings.appTitle,
    theme: AppTheme.light, darkTheme: AppTheme.dark,
    home: const TechnicianShell(),
  );
}

class TechnicianShell extends StatefulWidget {
  const TechnicianShell({super.key});
  @override
  State<TechnicianShell> createState() => _TechnicianShellState();
}

class _TechnicianShellState extends State<TechnicianShell> {
  int tab = 0;
  bool _scanActive = false;

  Future<void> _open(WorkSession session) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WorkEditor(initial: session),
    ));
  }

  Future<void> _start(WorkKind kind, {String device = '', InventoryReference? reference}) async {
    final now = DateTime.now().toUtc();
    await _open(WorkSession(id: const Uuid().v4(), kind: kind,
      createdAt: now, updatedAt: now, device: device, deviceReference: reference, structured: true));
  }

  Future<void> _scan() async {
    if (_scanActive || !context.read<DemoWorkBloc>().state.canOpen) return;
    setState(() => _scanActive = true);
    try {
      final value = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ScannerScreen()));
      if (!mounted || value == null) return;
      final inventory = context.read<InventoryCubit>();
      if (!inventory.state.canSelect) await inventory.refresh();
      if (!mounted) return;
      final selection = await Navigator.of(context).push<ScanSelection>(
        MaterialPageRoute(builder: (_) => ScanResolutionScreen(identifier: value)));
      if (!mounted || selection == null) return;
      final entry = selection.entry;
      if (!context.read<DemoWorkBloc>().state.canOpen ||
          (entry != null && (!inventory.state.canSelect || inventory.isClosed ||
            !identical(inventory.state, selection.snapshot)))) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          content: Text('Data lokal berubah. Mulai identifikasi kembali.'),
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
    final bloc = context.watch<DemoWorkBloc>();
    final state = bloc.state;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(builder: (context, constraints) {
      final availableHeight = constraints.maxHeight - MediaQuery.viewInsetsOf(context).bottom;
      final rail = TechnicianLayout.useRail(constraints.maxWidth, availableHeight, textScale);
      const labels = ['Beranda', 'Kendaraan', 'GPS', 'Aktivitas', 'Sync'];
      const icons = [Icons.home_outlined, Icons.local_shipping_outlined, Icons.sensors,
        Icons.assignment_outlined, Icons.sync];
      final page = !state.loaded
        ? Center(child: state.busy ? const CircularProgressIndicator() :
            FilledButton(onPressed: bloc.refresh, child: const Text('Coba lagi')))
        : switch (tab) {
          0 => _home(state),
          1 => const InventoryScreen(kind: InventoryKind.vehicle),
          2 => const InventoryScreen(kind: InventoryKind.device),
          3 => ActivityScreen(sessions: state.sessions, busy: !state.canOpen, onOpen: _open),
          _ => SyncCenter(operations: state.pending, sessions: state.sessions, onOpen: _open, busy: !state.canOpen, stale: state.stale),
        };
      return Scaffold(
        appBar: AppBar(title: Text('DEMO · ${['FMS Technician', 'Kendaraan', 'Perangkat', 'Aktivitas', 'Sinkronisasi'][tab]}'),
          actions: [IconButton(tooltip: 'Muat ulang data lokal',
            onPressed: state.busy ? null : bloc.refresh, icon: const Icon(Icons.refresh))]),
        body: SafeArea(child: Row(children: [
          // Keep the content subtree in the same slot across width changes.
          rail ? NavigationRail(
            selectedIndex: tab, labelType: NavigationRailLabelType.all,
            onDestinationSelected: (value) => setState(() => tab = value),
            destinations: [for (var i = 0; i < labels.length; i++)
              NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i]))],
          ) : const SizedBox.shrink(),
          if (rail) const VerticalDivider(width: 1) else const SizedBox.shrink(),
          Expanded(child: AdaptiveContent(child: LayoutBuilder(builder: (context, body) =>
            Column(children: [
              // The app bar always identifies demo mode, even in a short keyboard viewport.
              if (body.maxHeight >= 350)
                const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Card(child: ListTile(leading: Icon(Icons.science_outlined),
                    title: Text('DEMO — data sintetis saja'),
                    subtitle: Text('Tidak terhubung ke FMS. Tidak ada pengiriman data.')))),
              if (state.busy) const LinearProgressIndicator(),
              if (state.failure != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(workFailureMessage(state.failure!, afterCommit: state.committedRefreshFailed), style: TextStyle(color: Theme.of(context).colorScheme.error))),
              Expanded(child: page),
            ])))),
        ])),
        bottomNavigationBar: rail ? null : NavigationBar(selectedIndex: tab,
          labelBehavior: textScale > 1.5 ? NavigationDestinationLabelBehavior.alwaysHide :
            constraints.maxWidth < 360 ? NavigationDestinationLabelBehavior.onlyShowSelected :
              NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (value) => setState(() => tab = value),
          destinations: [for (var i = 0; i < labels.length; i++)
            NavigationDestination(icon: Icon(icons[i]), label: labels[i])]),
      );
    });
  }

  Widget _home(DemoWorkState state) {
    final drafts = state.sessions.where((s) => s.state == WorkState.draft);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Mulai pekerjaan', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: !state.canOpen || _scanActive ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan perangkat')),
      const SizedBox(height: 12),
      AdaptiveCards(children: [
        for (final kind in WorkKind.values)
          Card(child: ListTile(leading: Icon(kindIcon(kind)), title: Text(kindLabel(kind)),
            subtitle: const Text('Buat sesi pencatatan lokal'),
            trailing: const Icon(Icons.chevron_right),
            onTap: !state.canOpen ? null : () => _start(kind))),
      ]),
      const SizedBox(height: 16),
      Text('Lanjutkan pekerjaan', style: Theme.of(context).textTheme.titleLarge),
      if (drafts.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 16),
        child: Text('Belum ada draft tersimpan.')),
      for (final session in drafts.take(5)) _tile(session, !state.canOpen),
    ]);
  }

  Widget _tile(WorkSession session, bool busy) => Card(child: ListTile(
    leading: Icon(kindIcon(session.kind)),
    title: Text('${kindLabel(session.kind)} · ${session.unit.isEmpty ? "Belum ada unit" : session.unit}'),
    subtitle: Text(session.state == WorkState.draft ? 'Draft lokal' : 'Selesai lokal · Belum dikirim'),
    trailing: const Icon(Icons.chevron_right),
    onTap: busy ? null : () => _open(session),
  ));

}
