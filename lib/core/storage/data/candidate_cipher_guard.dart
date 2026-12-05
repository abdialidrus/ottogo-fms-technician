import 'package:sqlite3/sqlite3.dart';

import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';

/// Candidate format for synthetic M10.2B verification, not a released
/// database format. Never change parameters silently after activation.
abstract final class CandidateCipherProfile {
  static const cipher = 'chacha20';
  static const legacy = 0;
  static const kdfIterations = 64007;
  static const plaintextHeaderSize = 0;
  static const authentication = 1;
  static const legacyWal = 0;

  /// Fixed lowercase hex encoding of a 32-byte secret, used as a passphrase,
  /// not as a raw: key. Encoding validation does not establish entropy.
  static bool validPassphrase(String value) =>
      value.length == 64 &&
      value.codeUnits.every(
        (c) => (c >= 48 && c <= 57) || (c >= 97 && c <= 102),
      );
}

/// Raw connection setup only. Does not create/open files, retrieve keys,
/// verify scope, grant authorization, run migrations or publish a Drift
/// executor. Caller must own a fresh, exclusive, unkeyed connection and
/// close it on failure. Not registered in operational composition.
///
/// No SELECT before PRAGMA key: modern SQLite can access the schema even
/// for ostensibly schema-independent queries. No assertion-only guards.
/// Errors here are intentionally sanitized, especially key SQL failures.
final class CandidateCipherGuard {
  const CandidateCipherGuard();

  Result<void> configure(Database database, String passphrase) {
    if (!CandidateCipherProfile.validPassphrase(passphrase)) {
      return const Result.error(SecurityFailure());
    }
    try {
      if (database.select('PRAGMA main.cipher').isEmpty) {
        return const Result.error(SecurityFailure());
      }
      database
        ..execute("PRAGMA main.cipher = 'chacha20'")
        ..execute('PRAGMA main.legacy = 0')
        ..execute('PRAGMA main.kdf_iter = 64007')
        ..execute('PRAGMA main.plaintext_header_size = 0')
        ..execute('PRAGMA main.hmac_check = 1')
        ..execute('PRAGMA main.mc_legacy_wal = 0');
      if (!_matches(database, 'main.cipher', CandidateCipherProfile.cipher) ||
          !_matches(database, 'main.legacy', CandidateCipherProfile.legacy) ||
          !_matches(database, 'main.kdf_iter',
              CandidateCipherProfile.kdfIterations) ||
          !_matches(database, 'main.plaintext_header_size',
              CandidateCipherProfile.plaintextHeaderSize) ||
          !_matches(database, 'main.hmac_check',
              CandidateCipherProfile.authentication) ||
          !_matches(database, 'main.mc_legacy_wal',
              CandidateCipherProfile.legacyWal)) {
        return const Result.error(SecurityFailure());
      }
      // Only validated hexadecimal characters can reach this SQL literal.
      // Never log this statement or propagate the native exception.
      database.execute("PRAGMA main.key = '$passphrase'");
      final schema = database.select('SELECT count(*) FROM sqlite_schema');
      if (schema.length != 1 || schema.first.values.single is! int) {
        return const Result.error(SecurityFailure());
      }
      // Salt is supplementary codec evidence; not a full encryption proof.
      final salt = database.select(
        "SELECT sqlite3mc_codec_data('cipher_salt')",
      );
      if (salt.length != 1 ||
          salt.first.values.single is! String ||
          !RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(
            salt.first.values.single! as String,
          )) {
        return const Result.error(SecurityFailure());
      }
      database
        ..execute('PRAGMA foreign_keys = ON')
        ..execute('PRAGMA temp_store = MEMORY')
        ..execute('PRAGMA synchronous = FULL');
      if (!_matches(database, 'foreign_keys', 1) ||
          !_matches(database, 'temp_store', 2) ||
          !_matches(database, 'synchronous', 2) ||
          !_matches(database, 'journal_mode', 'delete')) {
        return const Result.error(SecurityFailure());
      }
      return const Result.ok(null);
    } on Object {
      // The boundary must not leak key-containing SQL or native details.
      // Caller must abandon this connection; no fallback or retry.
      return const Result.error(StorageFailure());
    }
  }

  bool _matches(Database database, String pragma, Object expected) {
    final rows = database.select('PRAGMA $pragma');
    return rows.length == 1 &&
        rows.first.values.length == 1 &&
        rows.first.values.single == expected;
  }
}
