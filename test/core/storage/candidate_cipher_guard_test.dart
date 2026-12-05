import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/data/candidate_cipher_guard.dart';
import 'package:sqlite3/sqlite3.dart';

String syntheticSecret() {
  final random = Random.secure();
  return List.generate(
    32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

const marker = 'FMS-SYNTHETIC-CIPHER-FIXTURE';
const guard = CandidateCipherGuard();

// Test-only raw executor user. No generated class, application table or
// schema migration. Production must use the real generated Drift database.
final class _FixtureUser implements QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details)
      async {}
}

void createFixture(File file, String secret) {
  final raw = sqlite3.open(file.path);
  try {
    expect(guard.configure(raw, secret), isA<Ok<void>>());
    raw
      ..execute('CREATE TABLE fixture (value TEXT NOT NULL)')
      ..execute('INSERT INTO fixture VALUES (?)', [marker])
      ..execute('PRAGMA user_version = 1');
  } finally {
    raw.close();
  }
}

void main() {
  late Directory directory;
  late File file;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('fms-cipher-fixture-');
    file = File('${directory.path}/synthetic.db');
  });
  tearDown(() {
    // Only the fresh synthetic directory created by this test.
    directory.deleteSync(recursive: true);
  });

  test('rejects malformed passphrases before using the connection', () {
    final raw = sqlite3.openInMemory();
    try {
      for (final invalid in ['', 'a' * 63, 'a' * 65, 'A' * 64,
        "a" * 63 + "'", 'a' * 64 + '\n']) {
        expect(guard.configure(raw, invalid),
            isA<Err<void>>().having((e) => e.failure, 'failure',
              const SecurityFailure()));
      }
      expect(CandidateCipherProfile.validPassphrase(syntheticSecret()), isTrue);
    } finally {
      raw.close();
    }
  });

  test('encrypted fixture reopens through keyed Drift executor', () async {
    final secret = syntheticSecret();
    createFixture(file, secret);
    final bytes = file.readAsBytesSync();
    expect(bytes.length, greaterThan(16));
    expect(bytes.take(16), isNot(orderedEquals('SQLite format 3\u0000'.codeUnits)));
    // Supporting evidence only; a marker scan is not cryptographic proof.
    expect(String.fromCharCodes(bytes), isNot(contains(marker)));
    final raw = sqlite3.open(file.path, mode: OpenMode.readOnly);
    NativeDatabase? executor;
    try {
      expect(guard.configure(raw, secret), isA<Ok<void>>());
      final adopted = NativeDatabase.opened(
        raw, enableMigrations: false, closeUnderlyingOnClose: true,
        logStatements: false, cachePreparedStatements: false,
      );
      executor = adopted;
      expect(await adopted.ensureOpen(_FixtureUser()), isTrue);
      final rows = await adopted.runSelect('SELECT value FROM fixture', []);
      expect(rows.single['value'], marker);
    } finally {
      if (executor == null) {
        raw.close();
      } else {
        await executor.close();
      }
    }
    expect(file.readAsBytesSync(), orderedEquals(bytes));
  });

  test('wrong passphrase rejected without modifying existing bytes', () {
    final secret = syntheticSecret();
    createFixture(file, secret);
    final before = file.readAsBytesSync();
    final wrong = '${secret[0] == '0' ? '1' : '0'}${secret.substring(1)}';
    final raw = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      expect(guard.configure(raw, wrong), isA<Err<void>>());
    } finally {
      raw.close();
    }
    expect(file.readAsBytesSync(), orderedEquals(before));
  });

  test('unkeyed read cannot read the encrypted fixture', () {
    createFixture(file, syntheticSecret());
    final before = file.readAsBytesSync();
    final raw = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      expect(() => raw.select('SELECT value FROM fixture'),
          throwsA(isA<SqliteException>()));
    } finally {
      raw.close();
    }
    expect(file.readAsBytesSync(), orderedEquals(before));
  });

  test('read-only open of missing file never creates a database', () {
    expect(() => sqlite3.open(file.path, mode: OpenMode.readOnly),
        throwsA(isA<SqliteException>()));
    expect(file.existsSync(), isFalse);
  });
}
