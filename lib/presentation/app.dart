import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../domain/work_session.dart';
import 'work_controller.dart';
import 'work_editor.dart';
import 'scanner_screen.dart';
import 'inventory_screen.dart';
import '../domain/inventory.dart';
import 'inventory_controller.dart';
import 'scan_resolution_screen.dart';

ThemeData technicianTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B71)),
  inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
);

class LockedApp extends StatelessWidget {
  const LockedApp({super.key, this.message =
      'Integrasi autentikasi belum tersedia. Gunakan mode demonstrasi hanya dengan data sintetis.'});
  final String message;
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: technicianTheme(), home: Scaffold(
      appBar: AppBar(title: const Text('FMS Technician')),
      body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(message))),
    ),
  );
}

String kindLabel(WorkKind kind) => switch (kind) {
  WorkKind.installation => 'Instalasi GPS',
  WorkKind.maintenance => 'Maintenance',
  WorkKind.calibration => 'Kalibrasi BBM',
};

IconData kindIcon(WorkKind kind) => switch (kind) {
  WorkKind.installation => Icons.electrical_services_outlined,
  WorkKind.maintenance => Icons.build_outlined,
  WorkKind.calibration => Icons.local_gas_station_outlined,
};

class TechnicianApp extends StatelessWidget {
  const TechnicianApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FMS Technician', theme: technicianTheme(),
    debugShowCheckedModeBanner: false, home: const TechnicianShell(),
  );
}

class TechnicianShell extends StatefulWidget {
  const TechnicianShell({super.key});
  @override
  State<TechnicianShell> createState() => _TechnicianShellState();
}

class _TechnicianShellState extends State<TechnicianShell> {
  int tab = 0;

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
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScannerScreen()));
    if (!mounted || value == null) return;
    final inventory = context.read<InventoryController>();
    if (!inventory.loaded || inventory.error != null) await inventory.refresh();
    if (!mounted) return;
    final selection = await Navigator.of(context).push<ScanSelection>(
      MaterialPageRoute(builder: (_) => ScanResolutionScreen(identifier: value)));
    if (!mounted || selection == null) return;
    final entry = selection.entry;
    await _start(selection.kind, device: entry?.identifier ?? value,
      reference: entry == null ? null : InventoryReference(
        id: entry.id, identifier: entry.identifier, site: entry.site));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WorkController>();
    return Scaffold(
      appBar: AppBar(title: Text(['FMS Technician', 'Kendaraan', 'Perangkat', 'Aktivitas', 'Sinkronisasi'][tab]),
        actions: [IconButton(tooltip: 'Muat ulang data lokal',
          onPressed: state.busy ? null : state.refresh, icon: const Icon(Icons.refresh))]),
      body: SafeArea(child: Column(children: [
        const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Card(child: ListTile(leading: Icon(Icons.science_outlined),
            title: Text('DEMO — data sintetis saja'),
            subtitle: Text('Tidak terhubung ke FMS. Tidak ada pengiriman data.')))),
        if (state.busy) const LinearProgressIndicator(),
        if (state.error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(state.error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        Expanded(child: !state.loaded
          ? Center(child: state.busy ? const CircularProgressIndicator() :
              FilledButton(onPressed: state.refresh, child: const Text('Coba lagi')))
          : switch (tab) {
            0 => _home(state),
            1 => const InventoryScreen(kind: InventoryKind.vehicle),
            2 => const InventoryScreen(kind: InventoryKind.device),
            3 => _activity(state),
            _ => _sync(state),
          }),
      ])),
      bottomNavigationBar: NavigationBar(selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Beranda'),
          NavigationDestination(icon: Icon(Icons.local_shipping_outlined), label: 'Kendaraan'),
          NavigationDestination(icon: Icon(Icons.sensors), label: 'GPS'),
          NavigationDestination(icon: Icon(Icons.assignment_outlined), label: 'Aktivitas'),
          NavigationDestination(icon: Icon(Icons.sync), label: 'Sync'),
        ]),
    );
  }

  Widget _home(WorkController state) {
    final drafts = state.sessions.where((s) => s.state == WorkState.draft);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Mulai pekerjaan', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: state.busy ? null : _scan,
        icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan perangkat')),
      const SizedBox(height: 12),
      for (final kind in WorkKind.values)
        Card(child: ListTile(leading: Icon(kindIcon(kind)), title: Text(kindLabel(kind)),
          subtitle: const Text('Buat sesi pencatatan lokal'),
          trailing: const Icon(Icons.chevron_right),
          onTap: state.busy ? null : () => _start(kind))),
      const SizedBox(height: 16),
      Text('Lanjutkan pekerjaan', style: Theme.of(context).textTheme.titleLarge),
      if (drafts.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 16),
        child: Text('Belum ada draft tersimpan.')),
      for (final session in drafts.take(5)) _tile(session, state.busy),
    ]);
  }

  Widget _activity(WorkController state) => state.sessions.isEmpty
    ? const Center(child: Text('Belum ada pekerjaan tersimpan.'))
    : ListView.builder(padding: const EdgeInsets.all(16), itemCount: state.sessions.length,
      itemBuilder: (_, i) => _tile(state.sessions[i], state.busy));

  Widget _tile(WorkSession session, bool busy) => Card(child: ListTile(
    leading: Icon(kindIcon(session.kind)),
    title: Text('${kindLabel(session.kind)} · ${session.unit.isEmpty ? "Belum ada unit" : session.unit}'),
    subtitle: Text(session.state == WorkState.draft ? 'Draft lokal' : 'Selesai lokal · Belum dikirim'),
    trailing: const Icon(Icons.chevron_right),
    onTap: busy ? null : () => _open(session),
  ));

  Widget _sync(WorkController state) => ListView(padding: const EdgeInsets.all(16), children: [
    Text('${state.pending.length} catatan menunggu integrasi',
      style: Theme.of(context).textTheme.titleLarge),
    const Padding(padding: EdgeInsets.symmetric(vertical: 12),
      child: Text('Pengiriman dinonaktifkan hingga kontrak backend dan kebijakan keamanan diverifikasi.')),
    for (final op in state.pending)
      Card(child: ListTile(leading: const Icon(Icons.cloud_off_outlined),
        title: Text('Sesi ${op.sessionId}'), subtitle: const Text('Tersimpan lokal · Belum dikirim'))),
  ]);
}
