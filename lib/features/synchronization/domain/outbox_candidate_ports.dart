import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'outbox_candidate_identity.dart';
import 'outbox_candidate_plan.dart';
import 'outbox_candidate_sources.dart';

/// Public fields are metadata, never authority. D must use exact private
/// owner-issued identity and verify persisted anchor/plan before publication.
abstract interface class OutboxAnchorReceipt {
  OutboxTerminalId get terminal;
}
abstract interface class OutboxPlanReceipt {
  OutboxPlanRevisionId get revision;
}

/// Explicit admission distinctions; no dispatch, claim, settlement or transport.
enum OutboxAdmissionOutcome {
  denied, busy, alreadyExists, staleAnchor, invalidIntent,
  committedCurrent, committedHidden, requiresReview,
}

abstract interface class SyntheticOutboxPlanOwner {
  Future<Result<OutboxAnchorReceipt?>> readAnchorReceipt(
    WorkspaceTicket ticket, OutboxWorkId work,
  );
  Future<Result<OutboxPlanReceipt?>> readPlanReceipt(
    WorkspaceTicket ticket, OutboxPlanId plan,
  );

  /// Zero operation local completion anchor; no plan inferred.
  Future<Result<OutboxAdmissionOutcome>> recordAnchor(
    WorkspaceTicket ticket, OutboxTerminalAnchor anchor,
  );

  /// One transaction in the future isolated synthetic owner.
  Future<Result<OutboxAdmissionOutcome>> admitAnchorAndPlan(
    WorkspaceTicket ticket, OutboxCandidatePlan plan,
  );

  /// Separate admission after prior completion; exact current anchor receipt
  /// required. Never rewrites the retained work marker or source observation.
  Future<Result<OutboxAdmissionOutcome>> admitPlan(
    WorkspaceTicket ticket, OutboxCandidatePlan plan, {required OutboxAnchorReceipt? receipt},
  );
}
