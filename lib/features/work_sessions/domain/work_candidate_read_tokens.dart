import 'work_candidate_identity.dart';

/// Caller-implementable handle; the owner must use identical(), never fields,
/// to compare against its current receipt. No authority is minted here.
abstract interface class CandidateWorkReadToken {}

/// Metadata only; the owner recognizes its own exact object identity.
abstract interface class CandidateWorkReceipt implements CandidateWorkReadToken {
  CandidateWorkRevisionId get revision;
}

/// In-process snapshot handle; no serialized authority or trusted freshness.
abstract interface class CandidateWorkProjectionToken {}

/// Owner-issued continuation only. No caller-supplied offset or scope.
abstract interface class CandidateWorkPageCursor {}
