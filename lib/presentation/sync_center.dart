import 'package:flutter/material.dart';
import '../domain/sync_operation.dart';
import '../domain/work_repository.dart';
import '../domain/work_session.dart';
import '../features/synchronization/domain/sync_projection.dart';
import '../features/work_sessions/presentation/work_kind_presentation.dart';

String syncLabel(SyncStatus status) => switch (status) {
  SyncStatus.blocked => 'Integrasi diblokir',
  SyncStatus.pending => 'Menunggu pengiriman',
  SyncStatus.inFlight => 'Klaim lokal tercatat',
  SyncStatus.retryScheduled => 'Percobaan ulang terjadwal',
  SyncStatus.unknownOutcome => 'Hasil belum diketahui',
  SyncStatus.conflict => 'Konflik',
  SyncStatus.rejected => 'Ditolak / perlu review',
  SyncStatus.confirmed => 'Status konfirmasi lokal',
};

String syncDescription(SyncStatus status) => switch (status) {
  SyncStatus.blocked => 'Kontrak dan akses backend belum tersedia. Data tetap lokal.',
  SyncStatus.pending => 'Status menunggu tercatat secara lokal; pengiriman dinonaktifkan.',
  SyncStatus.inFlight => 'Klaim tercatat secara lokal. Jangan ulangi operasi sebelum hasil diketahui.',
  SyncStatus.retryScheduled => 'Jadwal lokal tidak dijalankan. Retry hanya untuk operasi yang dipastikan belum diterapkan.',
  SyncStatus.unknownOutcome => 'Perlu rekonsiliasi resmi. Jangan kirim ulang secara manual.',
  SyncStatus.conflict => 'Perlu review konflik berdasarkan data server.',
  SyncStatus.rejected => 'Perlu review sebelum membuat operasi koreksi baru.',
  SyncStatus.confirmed => 'Status simulasi tercatat; bukan konfirmasi server atau bukti eksekusi GPS fisik.',
};

class SyncCenter extends StatefulWidget {
  const SyncCenter({super.key, required this.operations, required this.sessions,
    required this.onOpen, required this.busy, this.stale = false});
  final List<PendingOperation> operations;
  final List<WorkSession> sessions;
  final Future<void> Function(WorkSession) onOpen;
  final bool busy;
  final bool stale;

  @override
  State<SyncCenter> createState() => _SyncCenterState();
}

class _SyncCenterState extends State<SyncCenter> {
  SyncStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final projection = projectDemoSync(operations: widget.operations, sessions: widget.sessions);
    final counts = projection.counts;
    final records = projection.filtered(_filter);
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
            if (widget.stale)
              const Text('Daftar lokal belum mutakhir. Muat ulang sebelum membuka catatan.'),
            Text('${counts[SyncStatus.blocked]} diblokir · ${projection.reconciliationCount} perlu rekonsiliasi · ${counts[SyncStatus.confirmed]} status konfirmasi lokal'),
            const Text('Semua status berasal dari catatan demo; tidak ada bukti pengiriman atau eksekusi perangkat.'),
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
              child: Text(projection.rows.isEmpty ? 'Belum ada operasi lokal.' : 'Tidak ada operasi untuk status ini.')),
          ]);
        }
        final row = records[index - 1];
        final session = row.session;
        return Card(child: Padding(padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(contentPadding: EdgeInsets.zero,
              leading: Icon(row.needsReconciliation || row.status == SyncStatus.conflict ?
                  Icons.warning_amber : Icons.cloud_off_outlined),
              title: Text(session == null ? 'Sesi lokal' : '${kindLabel(session.kind)} · ${session.unit}'),
              subtitle: Text(syncLabel(row.status))),
            if (row.inconsistent)
              const Text('Catatan lokal tidak konsisten. Perlu review; tidak dapat dianggap berhasil.')
            else Text(syncDescription(row.status)),
            const SizedBox(height: 8),
            Text('Percobaan lokal: ${row.attempts?.toString() ?? "tidak valid"}'),
            if (row.scheduledAt != null)
              Text('Jadwal tercatat (tidak dijalankan): ${row.scheduledAt!.toLocal()}'),
            if (session != null && row.mayOpen)
              TextButton(onPressed: widget.busy || widget.stale ? null : () => widget.onOpen(session),
                child: const Text('Lihat catatan pekerjaan')),
          ])));
      });
  }
}
