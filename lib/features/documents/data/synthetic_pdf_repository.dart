import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../domain/demo_pdf.dart';
import '../domain/document_models.dart';
import '../domain/document_usecases.dart';

/// Generates samples only, from a fresh read of the synthetic repository.
/// No external fonts, URLs, signature images, filesystem or backend payloads.
final class SyntheticPdfRepository implements DemoPdfRepository {
  const SyntheticPdfRepository(this._detail);
  final GetBastDetail _detail;

  @override
  Future<Result<DemoPdf>> load(DemoPdfRequest request) async {
    final selected = request.detail;
    final fresh = await _detail(selected.bast.id);
    switch (fresh) {
      case Err<BastDetail>(:final failure):
        return Result.error(failure);
      case Ok<BastDetail>(:final value):
        if (value.bast.revision != selected.bast.revision ||
            !value.bast.id.startsWith('DEMO-BAST-')) {
          return const Result.error(ConflictFailure());
        }
        final fap = value.technicalFap;
        if (request.kind == DemoPdfKind.technicalFap) {
          final expected = selected.technicalFap;
          if (fap == null || expected == null) {
            return const Result.error(NotFoundFailure());
          }
          if (!fap.id.startsWith('DEMO-FAP-') || fap.id != expected.id ||
              fap.revision != expected.revision ||
              fap.unitLabels.length != expected.unitLabels.length ||
              !fap.unitLabels.every(expected.unitLabels.contains)) {
            return const Result.error(ConflictFailure());
          }
          return _build(request.kind, fap.number, fap.revision, [
            'TECHNICAL FAP / FAP TEKNIS',
            'Client / Klien: ${fap.client}',
            'Site / Lokasi: ${fap.site}',
            'Service / Layanan: ${fap.service}',
            'Technical projection only. No commercial data.',
          ], [
            'AUTHORIZED SAMPLE UNITS / UNIT CONTOH',
            ...fap.unitLabels,
            'Coverage is not a completeness guarantee.',
          ]);
        }
        final bast = value.bast;
        return _build(request.kind, bast.number, bast.revision, [
          'BAST / HANDOVER SAMPLE',
          'Client / Klien: ${bast.client}',
          'Site / Lokasi: ${bast.site}',
          'Service / Layanan: ${bast.service}',
          'Fixture state: ${bast.status.name}',
          'Handover observation (simulation): ${bast.handedOver}',
          'No signature evidence or official verification.',
        ], [
          'TECHNICAL ROWS / DATA TEKNIS',
          for (final row in bast.vehicles) ...[
            row.model,
            for (final field in TechnicalField.values)
              '${field.name}: ${row.values[field] ?? "not recorded"}',
          ],
          'SIGNER OBSERVATIONS / PENGESAHAN CONTOH',
          for (final signer in bast.signers)
            '${signer.role.name}: ${signer.observation.name} (simulation)',
        ]);
    }
  }

  Future<Result<DemoPdf>> _build(DemoPdfKind kind, String number,
      String revision, List<String> summary, List<String> details) async {
    // Fixed two-page synthetic fixtures. Reject unexpected size/characters,
    // avoiding layout overflow and fallback font/network loading.
    final all = [number, revision, ...summary, ...details];
    if (!number.startsWith('DEMO-') || summary.length > 25 ||
        details.length > 25 || all.any((s) => s.length > 100 ||
          s.codeUnits.any((c) => c < 32 || c > 126))) {
      return const Result.error(InvalidResponseFailure());
    }
    final document = pw.Document(title: 'DEMO - NOT AN OFFICIAL DOCUMENT');
    for (final (index, lines) in [summary, details].indexed) {
      document.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              width: double.infinity, color: PdfColors.red100,
              padding: const pw.EdgeInsets.all(12),
              child: pw.Text('DEMO - NOT AN OFFICIAL DOCUMENT',
                style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold,
                  color: PdfColors.red900)),
            ),
            pw.SizedBox(height: 18),
            pw.Text(number, style: pw.TextStyle(fontSize: 22,
              fontWeight: pw.FontWeight.bold)),
            pw.Text('Revision: $revision'),
            pw.SizedBox(height: 16),
            for (final line in lines) pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.Text(line, style: const pw.TextStyle(fontSize: 11))),
            pw.Spacer(),
            pw.Divider(),
            pw.Text('SYNTHETIC SAMPLE ONLY - NOT VALID FOR HANDOVER'),
            pw.Text('Page ${index + 1} / 2'),
          ],
        ),
      ));
    }
    final bytes = await document.save();
    if (bytes.isEmpty || bytes.lengthInBytes > 512 * 1024) {
      return const Result.error(InvalidResponseFailure());
    }
    return Result.ok(DemoPdf(kind: kind, number: number, revision: revision, bytes: bytes));
  }
}
