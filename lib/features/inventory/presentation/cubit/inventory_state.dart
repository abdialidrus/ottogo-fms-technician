import '../../../../core/domain/failure/failure.dart';
import '../../../../domain/inventory.dart';

/// Immutable local snapshot and refresh status. Entries shown after failure
/// are stale; they must not be selected as verified local references.
final class InventoryState {
  const InventoryState.initial()
    : entries = const [],
      loaded = false,
      busy = false,
      failure = null;

  InventoryState._({
    required Iterable<InventoryEntry> entries,
    required this.loaded,
    required this.busy,
    this.failure,
  }) : entries = List<InventoryEntry>.unmodifiable(entries);

  final List<InventoryEntry> entries;
  final bool loaded;
  final bool busy;
  final Failure? failure;

  bool get canSelect => loaded && !busy && failure == null;

  InventoryState refreshing() => InventoryState._(
    entries: entries,
    loaded: loaded,
    busy: true,
  );

  InventoryState succeeded(Iterable<InventoryEntry> values) =>
      InventoryState._(entries: values, loaded: true, busy: false);

  InventoryState failed(Failure reason) => InventoryState._(
    entries: entries,
    loaded: loaded,
    busy: false,
    failure: reason,
  );
}
