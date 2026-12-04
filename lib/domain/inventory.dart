enum InventoryKind { vehicle, device }

class InventoryEntry {
  const InventoryEntry({required this.id, required this.kind,
    required this.identifier, required this.site, required this.label,
    required this.updatedAt});
  final String id, identifier, site, label;
  final InventoryKind kind;
  final DateTime updatedAt;

  /// Demo search convention only, not an assertion of server identifier semantics.
  String get normalizedIdentifier => identifier.trim().toUpperCase();
  String get normalizedSite => site.trim().toUpperCase();
}

abstract interface class InventoryRepository {
  Future<List<InventoryEntry>> list();
  Future<void> save(InventoryEntry entry);
}

class DuplicateInventoryIdentifier implements Exception {
  const DuplicateInventoryIdentifier();
}

/// Only exact normalized matches; a caller must resolve multiple sites explicitly.
List<InventoryEntry> exactDeviceMatches(Iterable<InventoryEntry> entries, String identifier) {
  final key = identifier.trim().toUpperCase();
  if (key.isEmpty) return const [];
  return entries.where((e) => e.kind == InventoryKind.device &&
      e.normalizedIdentifier == key).toList(growable: false);
}

class StaleInventoryReference implements Exception {
  const StaleInventoryReference();
}
