import '../../../core/storage/domain/storage_identity.dart';
import 'master_bundle_rows.dart';

/// Isolated candidate namespace. Not an authentication grant or a catalog
/// lookup. Deliberately incompatible with real accounts and session fixtures.
final class MasterBundlePartition {
  MasterBundlePartition({required this.binding, required this.workspace}) {
    final owner = binding.owner;
    if (owner != workspace.owner ||
        owner.environment != StorageEnvironment.development ||
        owner.apiBase != Uri.parse('https://master-fixture.example.invalid/api/') ||
        (owner.accountId != 'synthetic-master-a' &&
         owner.accountId != 'synthetic-master-b')) {
      throw ArgumentError('Invalid master fixture partition.');
    }
  }

  final AccountStoreBinding binding;
  final WorkspaceIdentity workspace;

  @override
  bool operator ==(Object other) => other is MasterBundlePartition &&
      other.binding == binding && other.workspace == workspace;
  @override
  int get hashCode => Object.hash(binding, workspace);
  @override
  String toString() => 'MasterBundlePartition(redacted)';
}

final class MasterBundleIdentity {
  MasterBundleIdentity({required this.partition, required String generationId})
      : generationId = MasterBundleLimits.identifier(generationId);

  final MasterBundlePartition partition;
  final String generationId;

  @override
  bool operator ==(Object other) => other is MasterBundleIdentity &&
      other.partition == partition && other.generationId == generationId;
  @override
  int get hashCode => Object.hash(partition, generationId);
  @override
  String toString() => 'MasterBundleIdentity(redacted)';
}

enum MasterPageEvidence { nestedServer, rootTotalRequestContext }
enum MasterCoverage { unknown, partial, completeObserved }

/// Aggregate observation facts, not proof that the downloader actually
/// visited every page or that the backend supplied a consistent revision.
/// This model accepts completed observations only; partial/unknown cannot
/// become a bundle. D must independently validate each page.
final class MasterDatasetManifest {
  MasterDatasetManifest({
    required this.identity,
    required this.kind,
    required this.coverage,
    required this.recordCount,
    required this.expectedTotal,
    required this.pageCount,
    required this.requestedPageSize,
    required this.effectivePageSize,
    required this.evidence,
    required this.observedFrom,
    required this.observedThrough,
  }) {
    final root = kind == MasterDatasetKind.dataSources;
    final requiredSize = root ? 10 : 50;
    if (coverage != MasterCoverage.completeObserved ||
        requestedPageSize != requiredSize ||
        effectivePageSize < 1 || effectivePageSize > requestedPageSize ||
        (root && effectivePageSize != requestedPageSize) ||
        evidence != (root ? MasterPageEvidence.rootTotalRequestContext :
            MasterPageEvidence.nestedServer) ||
        expectedTotal < 0 ||
        expectedTotal > MasterBundleLimits.maxRecordsPerDataset ||
        recordCount != expectedTotal ||
        pageCount < 1 || pageCount > MasterBundleLimits.maxPages ||
        !observedFrom.isUtc || !observedThrough.isUtc ||
        observedThrough.isBefore(observedFrom)) {
      throw ArgumentError('Invalid candidate dataset manifest.');
    }
    final requiredPages = expectedTotal == 0 ? 1 :
        (expectedTotal + effectivePageSize - 1) ~/ effectivePageSize;
    if (pageCount != requiredPages) {
      throw ArgumentError('Inconsistent candidate page count.');
    }
  }

  final MasterBundleIdentity identity;
  final MasterDatasetKind kind;
  final MasterCoverage coverage;
  final int recordCount;
  final int expectedTotal;
  final int pageCount;
  final int requestedPageSize;
  final int effectivePageSize;
  final MasterPageEvidence evidence;
  final DateTime observedFrom;
  final DateTime observedThrough;

  @override
  String toString() => 'MasterDatasetManifest(redacted)';
}

final class MasterDatasetObservation {
  factory MasterDatasetObservation({
    required MasterDatasetManifest manifest,
    required Iterable<MasterBundleRow> rows,
  }) {
    final copy = <MasterBundleRow>[];
    final ids = <String>{};
    var bytes = 0;
    for (final row in rows) {
      if (copy.length >= manifest.recordCount ||
          row.kind != manifest.kind || !ids.add(row.id)) {
        throw ArgumentError('Invalid candidate dataset payload.');
      }
      bytes += row.logicalBytes;
      if (bytes > MasterBundleLimits.maxLogicalPayloadBytes) {
        throw ArgumentError('Candidate payload budget exceeded.');
      }
      copy.add(row);
    }
    if (copy.length != manifest.recordCount) {
      throw ArgumentError('Candidate payload count mismatch.');
    }
    return MasterDatasetObservation._(manifest, List.unmodifiable(copy), bytes);
  }

  const MasterDatasetObservation._(this.manifest, this.rows, this.logicalBytes);

  final MasterDatasetManifest manifest;
  final List<MasterBundleRow> rows;
  final int logicalBytes;

  @override
  String toString() => 'MasterDatasetObservation(redacted)';
}

/// One complete observed four-member bundle, in traversal order. Immutable
/// snapshots are structural evidence only, not scope/permission provenance.
/// Payload row membership in a real workspace must be independently verified.
final class MasterBundle {
  factory MasterBundle({
    required MasterBundleIdentity identity,
    required Iterable<MasterDatasetObservation> datasets,
  }) {
    final copy = <MasterDatasetKind, MasterDatasetObservation>{};
    DateTime? previousEnd;
    var bytes = 0;
    for (final dataset in datasets) {
      final manifest = dataset.manifest;
      if (copy.length >= MasterDatasetKind.values.length ||
          manifest.identity != identity ||
          manifest.kind != MasterDatasetKind.values[copy.length] ||
          (previousEnd != null && manifest.observedFrom.isBefore(previousEnd))) {
        throw ArgumentError('Invalid candidate bundle membership.');
      }
      bytes += dataset.logicalBytes;
      if (bytes > MasterBundleLimits.maxLogicalPayloadBytes) {
        throw ArgumentError('Candidate bundle budget exceeded.');
      }
      copy[manifest.kind] = dataset;
      previousEnd = manifest.observedThrough;
    }
    if (copy.length != MasterDatasetKind.values.length) {
      throw ArgumentError('Incomplete candidate bundle.');
    }
    return MasterBundle._(identity, Map.unmodifiable(copy), bytes);
  }

  const MasterBundle._(this.identity, this.datasets, this.logicalBytes);

  final MasterBundleIdentity identity;
  final Map<MasterDatasetKind, MasterDatasetObservation> datasets;
  final int logicalBytes;

  DateTime get observedFrom => datasets[MasterDatasetKind.organizations]!
      .manifest.observedFrom;
  DateTime get observedThrough => datasets[MasterDatasetKind.dataSources]!
      .manifest.observedThrough;

  @override
  String toString() => 'MasterBundle(redacted)';
}
