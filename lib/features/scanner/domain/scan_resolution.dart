import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/inventory.dart';

/// Provisional bounded demo identifier policy, not a backend grammar.
String? normalizeScanInput(String raw) {
  if (raw.length > 256 ||
      raw.runes.any((r) => r < 32 || (r >= 127 && r <= 159))) {
    return null;
  }
  final id = raw.trim();
  return id.isEmpty ? null : id;
}

enum CaptureDisposition { empty, invalid, ambiguous, single }

final class CaptureResolution {
  const CaptureResolution(this.disposition, {this.identifier});
  final CaptureDisposition disposition;
  final String? identifier;
}

CaptureResolution resolveCapture(Iterable<String?> values) {
  final distinct = <String>{};
  var invalid = false;
  for (final raw in values) {
    if (raw == null || raw.isEmpty) continue;
    final id = normalizeScanInput(raw);
    if (id == null) {
      invalid = true;
    } else {
      distinct.add(id);
    }
  }
  if (distinct.length > 1) {
    return const CaptureResolution(CaptureDisposition.ambiguous);
  }
  if (invalid) return const CaptureResolution(CaptureDisposition.invalid);
  if (distinct.isEmpty) return const CaptureResolution(CaptureDisposition.empty);
  return CaptureResolution(CaptureDisposition.single, identifier: distinct.single);
}

enum ScanMatchKind { unavailable, noMatch, unique, ambiguous, inconsistent }

final class ScanResolution {
  ScanResolution({
    required this.identifier, required this.kind,
    Iterable<InventoryEntry> matches = const [],
  }) : matches = List<InventoryEntry>.unmodifiable(matches);
  final String identifier;
  final ScanMatchKind kind;
  final List<InventoryEntry> matches;
}

/// Local demo observation only; no server or physical verification.
Result<ScanResolution> resolveDemoScan({
  required String raw,
  required Iterable<InventoryEntry> entries,
  required bool canSelect,
}) {
  final id = normalizeScanInput(raw);
  if (id == null) {
    return Result.error(ValidationFailure({'identifier': ['invalid']}));
  }
  if (!canSelect) {
    return Result.ok(ScanResolution(identifier: id, kind: ScanMatchKind.unavailable));
  }
  final all = entries.toList(growable: false);
  final matches = exactDeviceMatches(all, id);
  final counts = <String, int>{};
  for (final entry in all) {
    counts.update(entry.id, (n) => n + 1, ifAbsent: () => 1);
  }
  if (matches.any((e) => e.id.trim().isEmpty || counts[e.id] != 1)) {
    return Result.ok(ScanResolution(identifier: id, kind: ScanMatchKind.inconsistent));
  }
  return Result.ok(ScanResolution(identifier: id, matches: matches,
    kind: switch (matches.length) {
      0 => ScanMatchKind.noMatch,
      1 => ScanMatchKind.unique,
      _ => ScanMatchKind.ambiguous,
    }));
}

Result<InventoryEntry?> chooseDemoScan(ScanResolution resolution, {
  required bool manual, String? chosenId,
}) {
  if (manual) return const Result.ok(null);
  if (resolution.kind == ScanMatchKind.unique) {
    final match = resolution.matches.single;
    if (chosenId == null || chosenId == match.id) return Result.ok(match);
  }
  if (resolution.kind == ScanMatchKind.ambiguous && chosenId != null) {
    final matches = resolution.matches.where((e) => e.id == chosenId).toList();
    if (matches.length == 1) return Result.ok(matches.single);
  }
  return const Result.error(InvalidOperationFailure());
}
