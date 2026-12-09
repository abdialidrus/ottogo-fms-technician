import 'outbox_candidate_identity.dart';
import 'outbox_candidate_intents.dart';
import 'outbox_candidate_sources.dart';

enum OutboxCandidateState { blocked }

/// All authored operations begin blocked; there is no release/claim method.
final class OutboxCandidateOperation {
  OutboxCandidateOperation({required this.identity, required this.planRevision,
    required this.anchor, required this.ordinal, required this.intent}) {
    if (identity.partition != planRevision.plan.partition ||
        identity.partition != anchor.work.partition ||
        ordinal < 0 || ordinal >= OutboxCandidateLimits.maxOperationsPerPlan ||
        intent.sources.any((s) => s.partition != identity.partition)) {
      throw ArgumentError('Invalid outbox operation binding.');
    }
  }

  static const contractVersion = 'fixture-outbox-contract-v1';
  final OutboxOperationId identity;
  final OutboxPlanRevisionId planRevision;
  final OutboxTerminalId anchor;
  final int ordinal;
  final OutboxIntent intent;
  OutboxCandidateState get state => OutboxCandidateState.blocked;
  bool get dispatchEnabled => false;
  bool matches(OutboxCandidateOperation other) =>
      identity == other.identity && planRevision == other.planRevision &&
      anchor == other.anchor && ordinal == other.ordinal && intent.matches(other.intent);
  int get logicalBytes => OutboxCandidateLimits.bytes(
    [identity.value, planRevision.plan.value, planRevision.value, anchor.work.value,
      anchor.revisionId, anchor.markerId], allowance: 192) + intent.logicalBytes;
  @override
  String toString() => 'OutboxCandidateOperation(redacted)';
}

/// The only candidate predicate: attributable ACK plus revalidation.
/// It is not a physical-execution dependency or proof of server support.
enum OutboxDependencyCondition { attributedAcknowledgementAndRevalidation }

final class OutboxDependency {
  OutboxDependency({required this.prerequisite, required this.dependent,
    required this.condition}) {
    if (prerequisite == dependent || prerequisite.partition != dependent.partition) {
      throw ArgumentError('Invalid outbox dependency binding.');
    }
  }
  final OutboxOperationId prerequisite, dependent;
  final OutboxDependencyCondition condition;
  @override
  bool operator ==(Object other) => other is OutboxDependency &&
      prerequisite == other.prerequisite && dependent == other.dependent &&
      condition == other.condition;
  @override
  int get hashCode => Object.hash(prerequisite, dependent, condition);
  int get logicalBytes => OutboxCandidateLimits.bytes(
    [prerequisite.value, dependent.value], allowance: 48);
  @override
  String toString() => 'OutboxDependency(redacted)';
}

/// Candidate deliberately rejects even ordered overlapping targets until
/// a reviewed operation-specific ordering/precondition predicate is supplied.
bool outboxTargetsOverlap(OutboxCandidateOperation a, OutboxCandidateOperation b) =>
    a.identity.partition == b.identity.partition &&
    a.intent.resources.any((x) => b.intent.resources.any(x.overlaps));

final class OutboxCandidatePlan {
  factory OutboxCandidatePlan({required OutboxPlanRevisionId identity,
    required OutboxTerminalAnchor anchor, required DateTime recordedAt,
    required Iterable<OutboxCandidateOperation> operations,
    required Iterable<OutboxDependency> dependencies}) {
    final at = OutboxCandidateLimits.utc(recordedAt);
    if (identity.plan.partition != anchor.identity.work.partition ||
        at.isBefore(anchor.completedAt)) {
      throw ArgumentError('Invalid outbox plan binding or time.');
    }
    final rows = <OutboxOperationId, OutboxCandidateOperation>{};
    final ordinals = <int>{};
    for (final op in operations) {
      if (rows.length >= OutboxCandidateLimits.maxOperationsPerPlan ||
          rows.containsKey(op.identity) || !ordinals.add(op.ordinal) ||
          op.planRevision != identity || op.anchor != anchor.identity ||
          op.intent.recordedAt.isAfter(at) ||
          !op.intent.sources.every(anchor.contains)) {
        throw ArgumentError('Invalid outbox operation selection.');
      }
      rows[op.identity] = op;
    }
    if (rows.isEmpty || !List.generate(rows.length, (i) => i).every(ordinals.contains)) {
      throw ArgumentError('Invalid outbox plan ordinal sequence.');
    }
    final canonical = rows.values.toList()..sort((a, b) => a.ordinal.compareTo(b.ordinal));
    final edges = <OutboxDependency>{};
    for (final edge in dependencies) {
      if (edges.length >= OutboxCandidateLimits.maxEdgesPerPlan ||
          !rows.containsKey(edge.prerequisite) || !rows.containsKey(edge.dependent) ||
          !edges.add(edge)) {
        throw ArgumentError('Invalid outbox dependency membership or count.');
      }
    }
    final sortedEdges = edges.toList()..sort((a, b) {
      final first = a.prerequisite.value.compareTo(b.prerequisite.value);
      return first != 0 ? first : a.dependent.value.compareTo(b.dependent.value);
    });
    final order = _topological(rows, sortedEdges);
    for (var i = 0; i < canonical.length; i++) {
      for (var j = i + 1; j < canonical.length; j++) {
        if (outboxTargetsOverlap(canonical[i], canonical[j])) {
          throw ArgumentError('Unresolved overlapping outbox targets.');
        }
      }
    }
    final bytes = OutboxCandidateLimits.bytes(
      [identity.plan.value, identity.value, anchor.identity.work.value,
        anchor.identity.revisionId, anchor.identity.markerId], allowance: 192) +
      canonical.fold<int>(0, (sum, op) => sum + op.logicalBytes) +
      sortedEdges.fold<int>(0, (sum, edge) => sum + edge.logicalBytes);
    if (bytes + anchor.logicalBytes > OutboxCandidateLimits.maxStoreBytes) {
      throw ArgumentError('Outbox plan budget exceeded.');
    }
    return OutboxCandidatePlan._(identity, anchor, at, List.unmodifiable(canonical),
      List.unmodifiable(sortedEdges), List.unmodifiable(order), bytes);
  }
  const OutboxCandidatePlan._(this.identity, this.anchor, this.recordedAt,
    this.operations, this.dependencies, this.topologicalOrder, this.logicalBytes);

  final OutboxPlanRevisionId identity;
  final OutboxTerminalAnchor anchor;
  final DateTime recordedAt;
  final List<OutboxCandidateOperation> operations;
  final List<OutboxDependency> dependencies;
  final List<OutboxOperationId> topologicalOrder;
  final int logicalBytes;
  bool get dispatchEnabled => false;

  static List<OutboxOperationId> _topological(
      Map<OutboxOperationId, OutboxCandidateOperation> rows, List<OutboxDependency> edges) {
    final incoming = {for (final id in rows.keys) id: 0};
    final outgoing = {for (final id in rows.keys) id: <OutboxOperationId>[]};
    for (final edge in edges) {
      incoming[edge.dependent] = incoming[edge.dependent]! + 1;
      outgoing[edge.prerequisite]!.add(edge.dependent);
    }
    final ready = incoming.keys.where((id) => incoming[id] == 0).toList();
    final order = <OutboxOperationId>[];
    while (ready.isNotEmpty) {
      ready.sort((a, b) => a.value.compareTo(b.value));
      final id = ready.removeAt(0);
      order.add(id);
      for (final dependent in outgoing[id]!) {
        final next = incoming[dependent]! - 1;
        incoming[dependent] = next;
        if (next == 0) ready.add(dependent);
      }
    }
    if (order.length != rows.length) throw ArgumentError('Cyclic outbox dependency.');
    return order;
  }

  bool matches(OutboxCandidatePlan other) =>
      identity == other.identity && anchor.matches(other.anchor) &&
      recordedAt == other.recordedAt && logicalBytes == other.logicalBytes &&
      dependencies.length == other.dependencies.length && operations.length == other.operations.length &&
      List.generate(dependencies.length, (i) => dependencies[i] == other.dependencies[i]).every((v) => v) &&
      List.generate(operations.length, (i) => operations[i].matches(other.operations[i])).every((v) => v) &&
      outboxFieldsEqual(topologicalOrder, other.topologicalOrder);
  @override
  String toString() => 'OutboxCandidatePlan(redacted)';
}

/// Pure candidate ledger, not a repository, durable ID ledger or authority.
/// Retain all identities; no deletion, reuse, rebase, release or replacement.
final class OutboxCandidateInventory {
  factory OutboxCandidateInventory.empty(OutboxCandidatePartition partition,
      {int maxPlans = OutboxCandidateLimits.maxPlans,
      int maxOperations = OutboxCandidateLimits.maxOperations,
      int maxLogicalBytes = OutboxCandidateLimits.maxStoreBytes}) {
    if (maxPlans < 1 || maxPlans > OutboxCandidateLimits.maxPlans ||
        maxOperations < 1 || maxOperations > OutboxCandidateLimits.maxOperations ||
        maxLogicalBytes < 1 || maxLogicalBytes > OutboxCandidateLimits.maxStoreBytes) {
      throw ArgumentError('Invalid outbox candidate budget.');
    }
    return OutboxCandidateInventory._(partition, maxPlans, maxOperations, maxLogicalBytes,
      const {}, const {}, const {}, 0);
  }

  OutboxCandidateInventory._(this.partition, this.maxPlans, this.maxOperations, this.maxLogicalBytes,
      Map<OutboxWorkId, OutboxTerminalAnchor> anchors,
      Map<OutboxPlanId, OutboxCandidatePlan> plans,
      Map<OutboxOperationId, OutboxCandidateOperation> operations, this.logicalBytes)
    : anchors = Map.unmodifiable(anchors), plans = Map.unmodifiable(plans),
      operations = Map.unmodifiable(operations);

  final OutboxCandidatePartition partition;
  final int maxPlans, maxOperations, maxLogicalBytes, logicalBytes;
  final Map<OutboxWorkId, OutboxTerminalAnchor> anchors;
  final Map<OutboxPlanId, OutboxCandidatePlan> plans;
  final Map<OutboxOperationId, OutboxCandidateOperation> operations;

  /// Admit local completion with zero selected operations. Existing exact anchor
  /// is not a new admission; contradictory/reused work marker is rejected.
  OutboxCandidateInventory recordAnchor(OutboxTerminalAnchor anchor) {
    if (anchor.identity.work.partition != partition || anchors.containsKey(anchor.identity.work) ||
        anchors.length >= maxPlans || logicalBytes + anchor.logicalBytes > maxLogicalBytes) {
      throw ArgumentError('Invalid outbox terminal anchor admission.');
    }
    return OutboxCandidateInventory._(partition, maxPlans, maxOperations, maxLogicalBytes,
      {...anchors, anchor.identity.work: anchor}, plans, operations, logicalBytes + anchor.logicalBytes);
  }

  /// One immutable candidate transition; D will enforce the equivalent actual
  /// transaction and readback. Optional anchor admission must not be partial.
  OutboxCandidateInventory admitPlan(OutboxCandidatePlan plan, {required bool withAnchor}) {
    final current = anchors[plan.anchor.identity.work];
    if (plan.identity.plan.partition != partition ||
        plans.containsKey(plan.identity.plan) || plans.length >= maxPlans ||
        operations.length + plan.operations.length > maxOperations ||
        (withAnchor ? current != null : current == null || !current.matches(plan.anchor))) {
      throw ArgumentError('Invalid outbox plan admission.');
    }
    for (final op in plan.operations) {
      if (operations.containsKey(op.identity) ||
          operations.values.any((retained) => outboxTargetsOverlap(retained, op))) {
        throw ArgumentError('Reused operation or unresolved cross-plan target.');
      }
    }
    final prior = withAnchor ? recordAnchor(plan.anchor) : this;
    if (prior.logicalBytes + plan.logicalBytes > maxLogicalBytes) {
      throw ArgumentError('Outbox inventory budget exceeded.');
    }
    return OutboxCandidateInventory._(partition, maxPlans, maxOperations, maxLogicalBytes,
      prior.anchors, {...plans, plan.identity.plan: plan},
      {...operations, for (final op in plan.operations) op.identity: op},
      prior.logicalBytes + plan.logicalBytes);
  }

  @override
  String toString() => 'OutboxCandidateInventory(redacted)';
}
