import '../../domain/failure/failure.dart';

/// Caller must classify an error from a CURRENT attempt and the exact
/// reviewed endpoint/operation, not merely an HTTP status or raw body.
enum SessionFaultContext { profileVerification, scopedResource }

enum SessionFaultAction {
  /// Hide all projections and stop admission. A fresh verified online
  /// session is required; offline fallback is not enabled.
  suspendAndHide,

  /// Invalidate the attempt and close session-owned resources.
  invalidateAndClose,

  /// Deny the affected scope/operation; no implicit global grant or logout.
  blockAffectedScope,

  /// Cancellation never grants access or publishes an old result.
  discardCancelled,
}

/// Candidate policy for the later session coordinator. Does not perform
/// transitions, cancel requests, retry, close handles or change permissions.
abstract final class SessionFaultPolicy {
  static SessionFaultAction evaluate(
    Failure failure,
    SessionFaultContext context,
  ) {
    if (failure is CancelledFailure) {
      return SessionFaultAction.discardCancelled;
    }
    if (failure is InactiveAccountFailure || failure is SecurityFailure) {
      return SessionFaultAction.invalidateAndClose;
    }
    if (failure is AuthenticationFailure) {
      return SessionFaultAction.suspendAndHide;
    }
    if (failure is AuthorizationFailure) {
      return context == SessionFaultContext.profileVerification
          ? SessionFaultAction.invalidateAndClose
          : SessionFaultAction.blockAffectedScope;
    }
    if (failure is InvalidResponseFailure) {
      return context == SessionFaultContext.profileVerification
          ? SessionFaultAction.invalidateAndClose
          : SessionFaultAction.blockAffectedScope;
    }
    // Includes transport, storage, timeout, server and rate-limit failures.
    // A transient failure cannot create an offline authorization lease.
    return SessionFaultAction.suspendAndHide;
  }
}
