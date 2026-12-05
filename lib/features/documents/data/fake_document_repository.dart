import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../domain/document_models.dart';
import '../domain/document_repository.dart';

/// Deterministic, in-memory synthetic read fixtures. Never injected into an
/// authenticated or configured operational app. Grants model independent
/// access checks for tests; they are not operational permissions.
final class FakeDocumentRepository implements DocumentRepository {
  FakeDocumentRepository({
    Iterable<String>? allowedBastIds,
    Iterable<String>? allowedFapIds,
    this.simulateReadFailure = false,
  }) : _allowedBastIds = Set.unmodifiable(allowedBastIds ??
          List.generate(7, (i) => 'DEMO-BAST-00${i + 1}')),
       _allowedFapIds = Set.unmodifiable(allowedFapIds ??
          const ['DEMO-FAP-001', 'DEMO-FAP-002', 'DEMO-FAP-003']);

  final Set<String> _allowedBastIds;
  final Set<String> _allowedFapIds;
  final bool simulateReadFailure;

  static final _documents = List<BastSnapshot>.unmodifiable([
    _bast(1), _bast(2, companySigned: true), _bast(3, extra: true, units: 2),
    _bast(4, missingFields: true), _bast(5),
    _bast(6, finalDocument: true, handedOver: true, companySigned: true),
    _bast(7, finalDocument: true, companySigned: true),
    _bast(8), // deliberately outside default grants
  ]);
  static final _parents = Map<String, String>.unmodifiable({
    'DEMO-BAST-001': 'DEMO-FAP-001', 'DEMO-BAST-002': 'DEMO-FAP-001',
    'DEMO-BAST-003': 'DEMO-FAP-002', 'DEMO-BAST-004': 'DEMO-FAP-002',
    'DEMO-BAST-005': 'DEMO-FAP-004', // inaccessible related FAP
    'DEMO-BAST-006': 'DEMO-FAP-003', 'DEMO-BAST-007': 'DEMO-FAP-003',
    'DEMO-BAST-008': 'DEMO-FAP-004',
  });
  static final _faps = Map<String, TechnicalFap>.unmodifiable({
    for (var i = 1; i <= 4; i++)
      'DEMO-FAP-00$i': TechnicalFap(
        id: 'DEMO-FAP-00$i', number: 'DEMO-FAP-00$i', revision: 'demo-fap-r1',
        client: 'DEMO CLIENT $i', site: 'DEMO SITE $i',
        service: 'FMS + GPS',
        unitLabels: _documents.where((d) => _parents[d.id] == 'DEMO-FAP-00$i')
          .expand((d) => d.vehicles)
          .map((row) => row.values[TechnicalField.unit]!),
      ),
  });

  static BastSnapshot _bast(int index, {bool companySigned = false,
      bool extra = false, bool missingFields = false, int units = 1,
      bool finalDocument = false, bool handedOver = false}) {
    final group = switch (index) { 1 || 2 => 1, 3 || 4 => 2, 6 || 7 => 3, _ => 4 };
    final id = 'DEMO-BAST-00$index';
    return BastSnapshot(
      id: id, number: id, revision: 'demo-r1', client: 'DEMO CLIENT $group',
      site: 'DEMO SITE $group', service: 'FMS + GPS',
      status: finalDocument ? BastStatus.finalDocument : BastStatus.draft,
      handedOver: handedOver, pairLocked: index == 6,
      vehicles: [
        for (var row = 1; row <= units; row++)
          BastVehicle(id: '$id-ROW-$row', model: 'DEMO TRUCK',
            values: {
              TechnicalField.unit: 'DEMO-UNIT-$index-$row',
              TechnicalField.engine: missingFields ? null : 'DEMO-ENGINE-$index-$row',
              TechnicalField.chassis: 'DEMO-CHASSIS-$index-$row',
              TechnicalField.meter: missingFields ? null : '1200 HM',
            },
            fillCandidates: missingFields ? [TechnicalField.engine, TechnicalField.meter] : []),
      ],
      signers: [
        SignerSlot(id: '$id-PIC', role: SignerRole.client, requiredForReview: true,
          observation: finalDocument ? SignerObservation.recorded : SignerObservation.missing),
        SignerSlot(id: '$id-TECH', role: SignerRole.technician, requiredForReview: true,
          observation: companySigned ? SignerObservation.recorded : SignerObservation.missing),
        if (extra) SignerSlot(id: '$id-EXTRA', role: SignerRole.additional,
          requiredForReview: true, observation: SignerObservation.missing),
      ],
    );
  }

  @override
  Future<Result<List<BastSummary>>> listBast() async {
    if (simulateReadFailure) return const Result.error(NetworkFailure());
    return Result.ok(List.unmodifiable(_documents.where((d) =>
      _allowedBastIds.contains(d.id)).map((d) => d.summary)));
  }

  @override
  Future<Result<BastSnapshot>> readBast(String id) async {
    if (!_allowedBastIds.contains(id)) return const Result.error(NotFoundFailure());
    if (simulateReadFailure) return const Result.error(NetworkFailure());
    for (final document in _documents) {
      if (document.id == id) return Result.ok(document);
    }
    return const Result.error(NotFoundFailure());
  }

  @override
  Future<Result<TechnicalFap>> readRelatedTechnicalFap(String bastId) async {
    if (!_allowedBastIds.contains(bastId)) return const Result.error(NotFoundFailure());
    final parent = _parents[bastId];
    if (parent == null || !_allowedFapIds.contains(parent)) {
      return const Result.error(NotFoundFailure());
    }
    if (simulateReadFailure) return const Result.error(NetworkFailure());
    final fap = _faps[parent];
    if (fap == null) return const Result.error(NotFoundFailure());
    // The fixture exposes only units belonging to separately granted BASTs.
    // This is a restricted projection, not a completeness guarantee.
    final visibleUnits = _documents
      .where((d) => _allowedBastIds.contains(d.id) && _parents[d.id] == parent)
      .expand((d) => d.vehicles)
      .map((row) => row.values[TechnicalField.unit])
      .whereType<String>()
      .toSet();
    return Result.ok(TechnicalFap(
      id: fap.id, number: fap.number, revision: fap.revision,
      client: fap.client, site: fap.site, service: fap.service,
      unitLabels: fap.unitLabels.where(visibleUnits.contains),
    ));
  }
}
