import 'dart:convert';

import '../../../core/storage/domain/storage_identity.dart';
import '../../../core/storage/domain/store_lifecycle_models.dart';

/// Logical fixture budgets, not production storage or retry policy.
abstract final class OutboxCandidateLimits {
  static const maxOperationsPerPlan = 32;
  static const maxEdgesPerPlan = 64;
  static const maxPlans = 256;
  static const maxOperations = 1024;
  static const maxAttempts = 16;
  static const maxEvents = 64;
  static const maxStoreBytes = 32 * 1024 * 1024;
  static const maxSourcesPerAnchor = 64;
  static const maxFuelEdits = 32;
  static const maxTextBytes = 4096;

  static String id(String value) {
    final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
    if (match == null || match.end != value.length ||
        value == '.' || value == '..') {
      throw ArgumentError('Invalid outbox fixture identity.');
    }
    return value;
  }

  static String text(String value) {
    if (value.length > maxTextBytes || value.codeUnits.any((u) =>
        (u < 32 && u != 9 && u != 10 && u != 13) || (u >= 127 && u <= 159))) {
      throw ArgumentError('Invalid outbox fixture text.');
    }
    final bytes = utf8.encode(value);
    if (bytes.length > maxTextBytes || utf8.decode(bytes) != value) {
      throw ArgumentError('Invalid outbox fixture encoding.');
    }
    return value;
  }

  static DateTime utc(DateTime value) {
    if (!value.isUtc) throw ArgumentError('Outbox fixture UTC required.');
    return value;
  }

  /// Preserve integer versus binary64 tag; no rounding or unit conversion.
  static num measurement(num value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError('Invalid outbox fixture measurement.');
    }
    return value;
  }

  static int bytes(Iterable<String> values, {required int allowance}) =>
      allowance + values.fold<int>(0, (sum, v) => sum + utf8.encode(v).length);
}

final class OutboxCandidatePartition {
  OutboxCandidatePartition({required this.binding, required this.workspace}) {
    final owner = binding.owner;
    final store = switch (owner.accountId) {
      'synthetic-outbox-a' => '56565656565656565656565656565656',
      'synthetic-outbox-b' => '78787878787878787878787878787878',
      _ => null,
    };
    if (workspace.owner != owner || owner.environment != StorageEnvironment.development ||
        owner.apiBase != Uri.parse('https://outbox-fixture.example.invalid/api/') ||
        store == null || binding.storeId.value != store) {
      throw ArgumentError('Invalid outbox fixture partition.');
    }
  }

  static AccountStoreBinding get fixtureBinding => AccountStoreBinding(
    owner: AccountStoreIdentity(environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://outbox-fixture.example.invalid/api/'),
      accountId: 'synthetic-outbox-a'),
    storeId: StoreId('56565656565656565656565656565656'));

  final AccountStoreBinding binding;
  final WorkspaceIdentity workspace;
  @override
  bool operator ==(Object other) => other is OutboxCandidatePartition &&
      other.binding == binding && other.workspace == workspace;
  @override
  int get hashCode => Object.hash(binding, workspace);
  @override
  String toString() => 'OutboxCandidatePartition(redacted)';
}

/// Distinct typed local/target namespaces; never interpret as backend IDs.
sealed class OutboxFixtureId {
  OutboxFixtureId(String value) : value = OutboxCandidateLimits.id(value);
  final String value;
  @override
  bool operator ==(Object other) => other is OutboxFixtureId &&
      runtimeType == other.runtimeType && value == other.value;
  @override
  int get hashCode => Object.hash(runtimeType, value);
  @override
  String toString() => 'OutboxFixtureId(redacted)';
}
final class OutboxVehicleId extends OutboxFixtureId { OutboxVehicleId(super.value); }
final class OutboxGpsId extends OutboxFixtureId { OutboxGpsId(super.value); }
final class OutboxCalibrationId extends OutboxFixtureId { OutboxCalibrationId(super.value); }
final class OutboxPointId extends OutboxFixtureId { OutboxPointId(super.value); }
final class OutboxFuelEditId extends OutboxFixtureId { OutboxFuelEditId(super.value); }
final class OutboxSourceId extends OutboxFixtureId { OutboxSourceId(super.value); }

/// Independent scoped identities; operation ID is NOT scoped by plan ID.
sealed class OutboxScopedId {
  OutboxScopedId({required this.partition, required String value})
    : value = OutboxCandidateLimits.id(value);
  final OutboxCandidatePartition partition;
  final String value;
  @override
  bool operator ==(Object other) => other is OutboxScopedId &&
      runtimeType == other.runtimeType && partition == other.partition && value == other.value;
  @override
  int get hashCode => Object.hash(runtimeType, partition, value);
  @override
  String toString() => 'OutboxScopedId(redacted)';
}
final class OutboxWorkId extends OutboxScopedId {
  OutboxWorkId({required super.partition, required super.value});
}
final class OutboxPlanId extends OutboxScopedId {
  OutboxPlanId({required super.partition, required super.value});
}
final class OutboxOperationId extends OutboxScopedId {
  OutboxOperationId({required super.partition, required super.value});
}

final class OutboxTerminalId {
  OutboxTerminalId({required this.work, required String revisionId, required String markerId})
    : revisionId = OutboxCandidateLimits.id(revisionId),
      markerId = OutboxCandidateLimits.id(markerId);
  final OutboxWorkId work;
  final String revisionId, markerId;
  @override
  bool operator ==(Object other) => other is OutboxTerminalId &&
      other.work == work && other.revisionId == revisionId && other.markerId == markerId;
  @override
  int get hashCode => Object.hash(work, revisionId, markerId);
  @override
  String toString() => 'OutboxTerminalId(redacted)';
}

final class OutboxPlanRevisionId {
  OutboxPlanRevisionId({required this.plan, required String value})
    : value = OutboxCandidateLimits.id(value);
  final OutboxPlanId plan;
  final String value;
  @override
  bool operator ==(Object other) => other is OutboxPlanRevisionId &&
      other.plan == plan && other.value == value;
  @override
  int get hashCode => Object.hash(plan, value);
  @override
  String toString() => 'OutboxPlanRevisionId(redacted)';
}
