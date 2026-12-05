import 'package:sqlite3/sqlite3.dart';

import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';
import '../domain/storage_identity.dart';

/// Candidate versions, not a released format. Future upgrades require a
/// reviewed migration path and verified encrypted recovery evidence.
abstract final class CandidateSchemaVersion {
  static const format = 1;
  static const schema = 1;
}

/// Read-only sentinel verification on the caller's already keyed, exclusive
/// connection BEFORE handing it to Drift. Does not open files, prove the
/// cipher, authorize the session, or validate the complete schema.
final class RawSentinelVerifier {
  const RawSentinelVerifier();

  Result<StoreSentinel> verify(
    Database database,
    AccountStoreBinding expected,
  ) {
    try {
      final version = database.select('PRAGMA user_version');
      if (version.length != 1 ||
          !_exactInt(version.single.values.single, CandidateSchemaVersion.schema)) {
        return _blocked;
      }
      final rows = database.select(
        'SELECT singleton, store_id, environment, api_base, account_id, '
        'format_version, schema_version FROM store_identity LIMIT 2',
      );
      if (rows.length != 1) return _blocked;
      final row = rows.single;
      if (!_exactInt(row['singleton'], 1) ||
          row['store_id'] != expected.storeId.value ||
          row['environment'] != expected.owner.environment.name ||
          row['api_base'] != expected.owner.apiBase.toString() ||
          row['account_id'] != expected.owner.accountId ||
          !_exactInt(row['format_version'], CandidateSchemaVersion.format) ||
          !_exactInt(row['schema_version'], CandidateSchemaVersion.schema)) {
        return _blocked;
      }
      return Result.ok(StoreSentinel(
        binding: expected,
        formatVersion: CandidateSchemaVersion.format,
        schemaVersion: CandidateSchemaVersion.schema,
      ));
    } on Object {
      // No raw SQL, paths, identity or native exception details.
      return _blocked;
    }
  }

  static bool _exactInt(Object? value, int expected) =>
      value is int && value == expected;

  static const _blocked = Result<StoreSentinel>.error(SecurityFailure());
}
