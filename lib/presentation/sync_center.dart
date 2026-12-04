import 'package:flutter/material.dart';
import '../domain/sync_operation.dart';
import '../domain/work_repository.dart';
import '../domain/work_session.dart';
import 'app.dart' show kindLabel;

String syncLabel(SyncStatus status) => switch (status) {
  SyncStatus.blocked => 'Integrasi diblokir',
  SyncStatus.pending => 'Menunggu pengiriman',
  SyncStatus.inFlight => 'Sedang diproses',
  SyncStatus.retryScheduled => 'Percobaan ulang terjadwal',
  SyncStatus.unknownOutcome => 'Hasil belum diketahui',
  SyncStatus.conflict => 'Konflik',
  SyncStatus.rejected => 'Ditolak / perlu review',
  SyncStatus.confirmed => 'Konfirmasi tercatat',
};

String syncDescription(SyncStatus status) => switch (status) {
  SyncStatus.blocked => 'Kontrak dan akses backend belum tersedia. Data tetap lokal.',
  SyncStatus.pending => 'Operasi belum dikirim.',
  SyncStatus.inFlight => 'Jangan ulangi operasi sebelum hasil diketahui.',
  SyncStatus.retryScheduled => 'Hanya untuk operasi yang dipastikan belum diterapkan.',
  SyncStatus.unknownOutcome => 'Perlu rekonsiliasi resmi. Jangan kirim ulang secara manual.',
  SyncStatus.conflict => 'Perlu review konflik berdasarkan data server.',
  SyncStatus.rejected => 'Perlu review sebelum membuat operasi koreksi baru.',
  SyncStatus.confirmed => 'Konfirmasi adapter tercatat; bukan bukti eksekusi GPS fisik.',
};

class SyncCenter extends StatefulWidget {
  const SyncCenter({super.key, required this.operations, required this.sessions,
    required this.onOpen, required this.busy});
  final List<PendingOperation> operations;
  final List<WorkSession> sessions;
  final Future<void> Function(WorkSession) onOpen;
  final bool busy;

  @override
  State<SyncCenter> createState() => _SyncCenterState();
}

class _SyncCenterState extends State<SyncCenter> {
  SyncStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final sessions = {for (final session in widget.sessions) session.id: session};
    final counts = {for (final s in SyncStatus.values)
      s: widget.operations.where((o) => o.sync.status == s).length};
    final records = widget.operations.where((o) => _filter == null || o.sync.status == _filter).toList();
    return ListView.builder(padding: const EdgeInsets.all(16), itemCount: records.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Pusat sinkronisasi', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Card(child: ListTile(leading: Icon(Icons.lock_outline),
              title: Text('Pengiriman dinonaktifkan'),
              subtitle: Text('Mode demo tidak memiliki adapter FMS. Tidak ada data yang dikirim.'))),
            const SizedBox(height: 8),
            Text('${counts[SyncStatus.blocked]} diblokir · ${counts[SyncStatus.unknownOutcome]} hasil belum diketahui · ${counts[SyncStatus.confirmed]} konfirmasi tercatat'),
            const SizedBox(height: 12),
            DropdownButtonFormField<SyncStatus>(
              key: ValueKey(_filter), initialValue: _filter,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Filter status'),
              hint: const Text('Semua status'),
              items: SyncStatus.values.map((s) => DropdownMenuItem(
                value: s, child: Text('${syncLabel(s)} (${counts[s]})'))).toList(),
              onChanged: (value) => setState(() => _filter = value)),
            if (_filter != null) TextButton(onPressed: () => setState(() => _filter = null),
              child: const Text('Tampilkan semua status')),
            if (records.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(widget.operations.isEmpty ? 'Belum ada operasi lokal.' : 'Tidak ada operasi untuk status ini.')),
          ]);
        }
        final op = records[index - 1];
        final session = sessions[op.sessionId];
        final snapshot = op.sync;
        return Card(child: Padding(padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(contentPadding: EdgeInsets.zero,
              leading: Icon(snapshot.status == SyncStatus.confirmed ? Icons.check_circle_outline :
                snapshot.status == SyncStatus.unknownOutcome || snapshot.status == SyncStatus.conflict ?
                  Icons.warning_amber : Icons.cloud_off_outlined),
              title: Text(session == null ? 'Sesi lokal' : '${kindLabel(session.kind)} · ${session.unit}'),
              subtitle: Text(syncLabel(snapshot.status))),
            Text(syncDescription(snapshot.status)),
            const SizedBox(height: 8),
            Text('Percobaan: ${snapshot.attempts}'),
            if (snapshot.nextAttemptAt != null)
              Text('Jadwal lokal: ${snapshot.nextAttemptAt!.toLocal()}'),
            if (session != null) TextButton(onPressed: widget.busy ? null : () => widget.onOpen(session),
              child: const Text('Lihat catatan pekerjaan')),
          ])));
      });
  }
}
