import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/data/candidate_cipher_guard.dart';
import 'package:ottogo_fms_technician/core/storage/data/raw_sentinel_verifier.dart';
import 'package:ottogo_fms_technician/core/storage/data/secure_store_secret_source.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:sqlite3/sqlite3.dart';

const _guard = CandidateCipherGuard();
const _sentinel = RawSentinelVerifier();
final _binding = AccountStoreBinding(
  owner: AccountStoreIdentity(
    environment: StorageEnvironment.development,
    apiBase: Uri.parse('https://native-fixture.example.invalid/api/'),
    accountId: 'synthetic-native-fixture',
  ),
  storeId: StoreId('a' * 32),
);

void _create(File file, String key) {
  final raw = sqlite3.open(file.path);
  try {
    expect(_guard.configure(raw, key), isA<Ok<void>>());
    raw.execute('BEGIN');
    try {
      // Minimal native sentinel fixture, not generated schema parity.
      raw.execute('CREATE TABLE store_identity (singleton INTEGER PRIMARY KEY, '
          'store_id TEXT, environment TEXT, api_base TEXT, account_id TEXT, '
          'format_version INTEGER, schema_version INTEGER)');
      raw.execute('INSERT INTO store_identity VALUES (1, ?, ?, ?, ?, 1, 1)', [
        _binding.storeId.value, _binding.owner.environment.name,
        _binding.owner.apiBase.toString(), _binding.owner.accountId,
      ]);
      raw.execute('CREATE TABLE fixture (value TEXT NOT NULL)');
      raw.execute("INSERT INTO fixture VALUES ('committed-synthetic')");
      raw.execute('PRAGMA user_version = 1');
      raw.execute('COMMIT');
    } on Object {
      raw.execute('ROLLBACK');
      rethrow;
    }
  } finally {
    raw.close();
  }
}

/// Test-only preflight in an exclusively owned temporary directory.
/// No real filesystem admission/TOCTOU, key vault, catalog or native policy.
bool _verify(File file, String key, AccountStoreBinding expected) {
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
      FileSystemEntityType.file) return false;
  for (final suffix in ['-journal', '-wal', '-shm']) {
    if (FileSystemEntity.typeSync('${file.path}$suffix', followLinks: false) !=
        FileSystemEntityType.notFound) return false;
  }
  final handle = file.openSync();
  final List<int> header;
  try {
    header = handle.readSync(16);
  } finally {
    handle.closeSync();
  }
  if (header.length != 16 ||
      String.fromCharCodes(header) == 'SQLite format 3\u0000') return false;
  Database? raw;
  try {
    final opened = sqlite3.open(file.path, mode: OpenMode.readOnly);
    raw = opened;
    return _guard.configure(opened, key) is Ok<void> &&
        _sentinel.verify(opened, expected) is Ok<StoreSentinel>;
  } on Object {
    return false;
  } finally {
    raw?.close();
  }
}

void main() {
  late Directory directory;
  late File file;
  late String key;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('fms-native-recovery-');
    file = File('${directory.path}/synthetic.db');
    key = const SecureStoreSecretSource().generate().forStorageBoundary;
  });
  tearDown(() => directory.deleteSync(recursive: true));

  test('keyed fixture verifies identity without changing file bytes', () {
    _create(file, key);
    final before = file.readAsBytesSync();
    expect(_verify(file, key, _binding), isTrue);
    expect(file.readAsBytesSync(), orderedEquals(before));
  });

  test('wrong key or account sentinel rejects without rewriting bytes', () {
    _create(file, key);
    final before = file.readAsBytesSync();
    final wrong = '${key[0] == '0' ? '1' : '0'}${key.substring(1)}';
    expect(_verify(file, wrong, _binding), isFalse);
    final other = AccountStoreBinding(
      owner: AccountStoreIdentity(
        environment: _binding.owner.environment, apiBase: _binding.owner.apiBase,
        accountId: 'other-synthetic-account',
      ), storeId: _binding.storeId,
    );
    expect(_verify(file, key, other), isFalse);
    expect(file.readAsBytesSync(), orderedEquals(before));
  });

  test('plaintext header is rejected without applying key or converting', () {
    final raw = sqlite3.open(file.path);
    try {
      raw.execute('CREATE TABLE fixture (value TEXT)');
      raw.execute("INSERT INTO fixture VALUES ('plaintext-synthetic')");
    } finally {
      raw.close();
    }
    final before = file.readAsBytesSync();
    expect(String.fromCharCodes(before.take(16)), 'SQLite format 3\u0000');
    expect(_verify(file, key, _binding), isFalse);
    expect(file.readAsBytesSync(), orderedEquals(before));
  });

  test('tampered first encrypted page is rejected and preserved', () {
    _create(file, key);
    expect(_verify(file, key, _binding), isTrue);
    final bytes = file.readAsBytesSync();
    expect(bytes.length, greaterThan(100));
    bytes[100] ^= 1;
    file.writeAsBytesSync(bytes, flush: true);
    final tampered = file.readAsBytesSync();
    expect(_verify(file, key, _binding), isFalse);
    expect(file.readAsBytesSync(), orderedEquals(tampered));
  });

  test('unexpected sidecars block verification and remain untouched', () {
    _create(file, key);
    final before = file.readAsBytesSync();
    for (final suffix in ['-journal', '-wal', '-shm']) {
      final sidecar = File('${file.path}$suffix')..writeAsStringSync('synthetic');
      expect(_verify(file, key, _binding), isFalse);
      expect(sidecar.readAsStringSync(), 'synthetic');
      expect(file.readAsBytesSync(), orderedEquals(before));
      // Explicit fixture cleanup only, never an operational recovery path.
      sidecar.deleteSync();
    }
  });

  test('missing and truncated fixture paths are never recreated', () {
    expect(_verify(file, key, _binding), isFalse);
    expect(file.existsSync(), isFalse);
    file.writeAsBytesSync([1, 2, 3]);
    expect(_verify(file, key, _binding), isFalse);
    expect(file.readAsBytesSync(), [1, 2, 3]);
  });

  test('rollback then close/reopen retains only committed synthetic record', () {
    _create(file, key);
    final raw = sqlite3.open(file.path, mode: OpenMode.readWrite);
    try {
      expect(_guard.configure(raw, key), isA<Ok<void>>());
      expect(_sentinel.verify(raw, _binding), isA<Ok<StoreSentinel>>());
      raw.execute('BEGIN IMMEDIATE');
      raw.execute("INSERT INTO fixture VALUES ('uncommitted-synthetic')");
      raw.execute('ROLLBACK');
    } finally {
      raw.close();
    }
    expect(_verify(file, key, _binding), isTrue);
    final reopened = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      expect(_guard.configure(reopened, key), isA<Ok<void>>());
      expect(reopened.select('SELECT value FROM fixture').map((r) => r['value']),
          ['committed-synthetic']);
    } finally {
      reopened.close();
    }
  });
}
