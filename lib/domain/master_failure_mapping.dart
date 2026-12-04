import '../core/domain/failure/failure.dart';
import 'master_data.dart';

/// Shared mapping for master pagination failures, used by multiple features.
Failure mapMasterFailure(MasterFailure failure) => switch (failure.kind) {
  MasterFailureKind.invalidResponse => const InvalidResponseFailure(),
  MasterFailureKind.inconsistentPagination => const ConflictFailure(),
  MasterFailureKind.downloadLimit => const InvalidOperationFailure(),
  MasterFailureKind.scopeMismatch => const AuthorizationFailure(),
  MasterFailureKind.storage => const StorageFailure(),
};
