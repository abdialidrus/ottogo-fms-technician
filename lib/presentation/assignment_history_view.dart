import 'package:flutter/material.dart';
import '../domain/device_assignment.dart';
import 'adaptive_layout.dart';

/// Pure presentation; only supply an authorized, validated history.
/// Not yet registered in the operational workspace.
class AssignmentHistoryView extends StatelessWidget {
  const AssignmentHistoryView({super.key, required this.history, this.loading = false,
    this.error = false, this.onRefresh});
  final DeviceAssignmentHistory? history;
  final bool loading, error;
  final VoidCallback? onRefresh;

  String _date(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final format = MaterialLocalizations.of(context);
    return '${format.formatMediumDate(local)} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: true)}';
  }

  @override
  Widget build(BuildContext context) {
    final records = history?.records ?? const <DeviceAssignmentRecord>[];
    return AdaptiveContent(child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Riwayat pemasangan GPS', style: Theme.of(context).textTheme.headlineSmall),
      if (onRefresh != null) Align(alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(onPressed: loading ? null : onRefresh,
          icon: const Icon(Icons.refresh), label: const Text('Muat ulang'))),
      if (loading) const LinearProgressIndicator(),
      if (error) const Text('Riwayat tidak dapat diperbarui. Periksa koneksi dan akses.'),
      if (history != null) ...[
        Text('Diambil: ${_date(context,history!.fetchedAt)} (waktu perangkat)'),
        const Text('Kelengkapan riwayat belum terverifikasi. Data ini bukan bukti kondisi GPS saat ini.'),
        if (records.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Tidak ada record dalam respons.')),
        for (final record in records) Padding(padding: const EdgeInsets.only(top: 12),
          child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(record.deviceModel ?? 'Model tidak tersedia',
                style: Theme.of(context).textTheme.titleMedium),
              Text(record.deviceExternalId ?? 'External ID tidak tersedia'),
              const SizedBox(height: 8),
              Text(record.inconsistentPeriod ? 'Periode perlu diperiksa' :
                record.active ? 'Relasi aktif pada riwayat' : 'Relasi tidak aktif pada riwayat'),
              const SizedBox(height: 12),
              AdaptiveCards(children: [
                _Field(label:'Waktu pemasangan', value:_date(context,record.assignedAt)),
                _Field(label:'Waktu pelepasan', value:record.unassignedAt == null ?
                  'Tidak tercatat' : _date(context,record.unassignedAt!)),
                _Field(label:'Status master GPS', value:record.deviceActive ? 'Aktif' : 'Tidak aktif'),
                _Field(label:'Protokol', value:record.deviceProtocol ?? 'Tidak tersedia'),
              ]),
            ],
          )))),
      ] else if (!loading && !error)
        const Text('Belum ada riwayat terverifikasi untuk ditampilkan.'),
    ]));
  }
}
class _Field extends StatelessWidget {
  const _Field({required this.label,required this.value});
  final String label,value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment:CrossAxisAlignment.start,
    children:[Text(label,style:Theme.of(context).textTheme.bodySmall),Text(value)]);
}
