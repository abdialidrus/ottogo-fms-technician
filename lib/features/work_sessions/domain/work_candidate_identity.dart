import 'dart:convert';

import '../../../core/storage/domain/storage_identity.dart';
import '../../../core/storage/domain/store_lifecycle_models.dart';

/// Synthetic budgets only; no operational capacity or retention promise.
abstract final class WorkCandidateLimits {
  static const maxTextBytes = 4096;
  static const maxChecklist = 32;
  static const maxEvidence = 32;
  static const maxRevisions = 256;
  static const maxHistoryBytes = 8 * 1024 * 1024;
  static const maxRoots = 256;
  static const maxStoreBytes = 32 * 1024 * 1024;

  static String id(String value) {
    final match = RegExp(r'^[A-Za-z0-9._~-]{1,128}$').firstMatch(value);
    if (match == null || match.end != value.length ||
        value == '.' || value == '..') {
      throw ArgumentError('Invalid work fixture identifier.');
    }
    return value;
  }

  /// Preserve spaces, tab and line breaks, including incomplete form input.
  /// Reject other controls and lossy UTF-8 (unpaired surrogates).
  static String text(String value) {
    if (value.length > maxTextBytes ||
        value.codeUnits.any((u) =>
            (u < 32 && u != 9 && u != 10 && u != 13) ||
            (u >= 127 && u <= 159))) {
      throw ArgumentError('Invalid work fixture text.');
    }
    final bytes = utf8.encode(value);
    if (bytes.length > maxTextBytes || utf8.decode(bytes) != value) {
      throw ArgumentError('Invalid work fixture encoding.');
    }
    return value;
  }

  static DateTime utc(DateTime value) {
    if (!value.isUtc) throw ArgumentError('Work fixture UTC required.');
    return value;
  }

  static int measure(Iterable<String> values, {required int allowance}) =>
      allowance + values.fold<int>(0, (sum, v) => sum + utf8.encode(v).length);
}

final class WorkCandidatePartition {
  WorkCandidatePartition({required this.binding, required this.workspace}) {
    final owner = binding.owner;
    final store = switch (owner.accountId) {
      'synthetic-work-a' => '12121212121212121212121212121212',
      'synthetic-work-b' => '34343434343434343434343434343434',
      _ => null,
    };
    if (workspace.owner != owner ||
        owner.environment != StorageEnvironment.development ||
        owner.apiBase != Uri.parse('https://work-fixture.example.invalid/api/') ||
        store == null || binding.storeId.value != store) {
      throw ArgumentError('Invalid work fixture partition.');
    }
  }

  static AccountStoreBinding get fixtureBinding => AccountStoreBinding(
    owner: AccountStoreIdentity(
      environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://work-fixture.example.invalid/api/'),
      accountId: 'synthetic-work-a',
    ),
    storeId: StoreId('12121212121212121212121212121212'),
  );

  final AccountStoreBinding binding;
  final WorkspaceIdentity workspace;

  @override
  bool operator ==(Object other) => other is WorkCandidatePartition &&
      other.binding == binding && other.workspace == workspace;
  @override
  int get hashCode => Object.hash(binding, workspace);
  @override
  String toString() => 'WorkCandidatePartition(redacted)';
}

final class CandidateWorkId {
  CandidateWorkId({required this.partition, required String value})
    : value = WorkCandidateLimits.id(value);
  final WorkCandidatePartition partition;
  final String value;
  @override
  bool operator ==(Object other) => other is CandidateWorkId &&
      other.partition == partition && other.value == value;
  @override
  int get hashCode => Object.hash(partition, value);
  @override
  String toString() => 'CandidateWorkId(redacted)';
}

final class CandidateWorkRevisionId {
  CandidateWorkRevisionId({required this.work, required String value})
    : value = WorkCandidateLimits.id(value);
  final CandidateWorkId work;
  final String value;
  @override
  bool operator ==(Object other) => other is CandidateWorkRevisionId &&
      other.work == work && other.value == value;
  @override
  int get hashCode => Object.hash(work, value);
  @override
  String toString() => 'CandidateWorkRevisionId(redacted)';
}
