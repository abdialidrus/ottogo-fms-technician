import 'package:flutter/material.dart';
import '../domain/work_session.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.sessions, required this.busy, required this.onOpen});
  final List<WorkSession> sessions;
  final bool busy;
  final Future<void> Function(WorkSession) onOpen;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final _search = TextEditingController();
  WorkKind? _kind;
  WorkState? _state;

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final records = widget.sessions.where((s) =>
      (_kind == null || s.kind == _kind) &&
      (_state == null || s.state == _state) &&
      (query.isEmpty || s.unit.toLowerCase().contains(query) ||
        s.device.toLowerCase().contains(query) ||
        (s.vehicleReference?.site.toLowerCase().contains(query) ?? false) ||
        (s.deviceReference?.site.toLowerCase().contains(query) ?? false))).toList();
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: records.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: _search, onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Cari unit, GPS atau site', prefixIcon: Icon(Icons.search))),
            const SizedBox(height: 12),
            DropdownButtonFormField<WorkKind>(key: ValueKey(_kind), initialValue: _kind,
              isExpanded: true, hint: const Text('Semua jenis pekerjaan'),
              decoration: const InputDecoration(labelText: 'Jenis pekerjaan'),
              items: WorkKind.values.map((k) => DropdownMenuItem(value: k, child: Text(kindLabel(k)))).toList(),
              onChanged: (v) => setState(() => _kind = v)),
            const SizedBox(height: 12),
            DropdownButtonFormField<WorkState>(key: ValueKey(_state), initialValue: _state,
              isExpanded: true, hint: const Text('Semua status lokal'),
              decoration: const InputDecoration(labelText: 'Status pekerjaan'),
              items: const [
                DropdownMenuItem(value: WorkState.draft, child: Text('Draft')),
                DropdownMenuItem(value: WorkState.completedLocally, child: Text('Selesai lokal')),
              ], onChanged: (v) => setState(() => _state = v)),
            TextButton(onPressed: () => setState(() { _search.clear(); _kind = null; _state = null; }),
              child: const Text('Reset filter')),
            Text('${records.length} pekerjaan'),
            if (records.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(widget.sessions.isEmpty ? 'Belum ada pekerjaan.' : 'Tidak ada hasil yang cocok.')),
          ]);
        }
        final s = records[index - 1];
        return Card(child: ListTile(
          leading: Icon(kindIcon(s.kind)),
          title: Text('${kindLabel(s.kind)} · ${s.unit.isEmpty ? "Belum ada unit" : s.unit}'),
          subtitle: Text('${s.device.isEmpty ? "Belum ada GPS" : s.device}\n${s.state == WorkState.draft ? "Draft lokal" : "Selesai lokal · lihat status di Sync"}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.busy ? null : () => widget.onOpen(s),
        ));
      });
  }
}
