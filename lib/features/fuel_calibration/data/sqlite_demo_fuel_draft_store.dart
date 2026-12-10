import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/fuel_calibration.dart';
import '../../device_assignment/data/demo_vehicle_operations.dart';
import '../domain/demo_fuel_draft_store.dart';
import 'demo_fuel_snapshot.dart';

/// Legacy plaintext demo DB only. Never register in operational composition.
/// The exact fabricated baseline must match; no automatic rebase or dispatch.
final class SqliteDemoFuelDraftStore implements DemoFuelDraftStore {
  SqliteDemoFuelDraftStore(this._db) {
    final catalog = DemoVehicleOperations();
    _baselines = {
      for (final vehicle in catalog.vehicles)
        'demo-fuel-${vehicle.id}':
            _signature(demoFuelSnapshot(catalog.workspace, vehicle)),
    };
  }

  final Database _db;
  late final Map<String, String> _baselines;
  static const _table = 'demo_fuel_drafts';
  static const _maxEdits = 1000;
  static const _maxBody = 512000;

  static Future<void> createSchema(DatabaseExecutor db) => db.execute(
    'CREATE TABLE $_table ('
    'calibration_id TEXT PRIMARY KEY NOT NULL, '
    'baseline TEXT NOT NULL, body TEXT NOT NULL)',
  );

  static String _signature(FuelCalibrationSnapshot snapshot) {
    final workspace = snapshot.workspace;
    final calibration = snapshot.calibration;
    List<Object?> point(FuelCalibrationPoint p) => [
      p.id, p.calibrationId, p.mv, p.liters, p.active,
      p.createdAt.toUtc().toIso8601String(),
    ];
    return jsonEncode([
      1, workspace.account.origin, workspace.account.accountId,
      workspace.account.scopeKey, workspace.organizationId, workspace.groupId,
      calibration.id, calibration.vehicleId, calibration.vehicle.id,
      calibration.vehicle.organizationId, calibration.vehicle.active,
      calibration.vehicle.plateNumber, calibration.vehicle.name,
      calibration.active, calibration.tankCapacityL,
      calibration.createdAt.toUtc().toIso8601String(),
      snapshot.fetchedAt.toUtc().toIso8601String(),
      calibration.points.map(point).toList(),
      snapshot.points.map(point).toList(),
    ]);
  }

  String? _baseline(FuelCalibrationSnapshot snapshot) {
    final known = _baselines[snapshot.calibration.id];
    return known != null && known == _signature(snapshot) ? known : null;
  }

  static String _encode(FuelCalibrationDraft draft) {
    if (draft.edits.length > _maxEdits) {
      throw const FormatException('Demo draft edit limit.');
    }
    final body = jsonEncode([
      for (final edit in draft.edits)
        [
          if (edit.localId.length > 256 ||
              (edit.existingPointId?.length ?? 0) > 256)
            throw const FormatException('Demo draft identity limit.')
          else
            edit.localId,
          edit.existingPointId,
          edit.measurement.mv,
          edit.measurement.liters,
        ],
    ]);
    if (body.length > _maxBody) {
      throw const FormatException('Demo draft size limit.');
    }
    return body;
  }

  static FuelCalibrationDraft _decode(
    FuelCalibrationSnapshot original,
    Object? body,
  ) {
    if (body is! String || body.length > _maxBody) {
      throw const FormatException('Invalid demo draft.');
    }
    final Object? decoded = jsonDecode(body);
    if (decoded is! List<Object?> || decoded.length > _maxEdits) {
      throw const FormatException('Invalid demo draft list.');
    }
    final edits = <FuelPointDraft>[];
    for (final row in decoded) {
      if (row is! List<Object?> || row.length != 4) {
        throw const FormatException('Invalid demo draft row.');
      }
      final id = row[0];
      final target = row[1];
      final mv = row[2];
      final liters = row[3];
      if (id is! String || id.length > 256 ||
          (target != null && (target is! String || target.length > 256)) ||
          mv is! num || liters is! num) {
        throw const FormatException('Invalid demo draft fields.');
      }
      edits.add(FuelPointDraft(
        localId: id,
        existingPointId: target as String?,
        measurement: FuelPointMeasurement(mv: mv, liters: liters.toDouble()),
      ));
    }
    final draft = FuelCalibrationDraft(original: original, edits: edits);
    if (_encode(draft) != body) {
      throw const FormatException('Noncanonical demo draft.');
    }
    return draft;
  }

  static Future<Map<String, Object?>?> _row(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query(_table, where: 'calibration_id = ?',
      whereArgs: [id], limit: 2);
    if (rows.length > 1) throw const FormatException('Duplicate demo draft.');
    return rows.isEmpty ? null : rows.single;
  }

  /// Read inside the caller's local snapshot transaction. Validate every
  /// retained row against exact fixture identity and canonical proposals.
  /// Unknown/corrupt rows fail the summary, not silently counted as zero.
  static Future<Result<DemoFuelDraftSummary>> summarize(
    DatabaseExecutor executor,
  ) async {
    try {
      final catalog = DemoVehicleOperations();
      final originals = {
        for (final vehicle in catalog.vehicles)
          'demo-fuel-${vehicle.id}': demoFuelSnapshot(catalog.workspace, vehicle),
      };
      final rows = await executor.query(_table, limit: originals.length + 1);
      if (rows.length > originals.length) {
        return const Result.error(StorageFailure());
      }
      var calibrations = 0;
      var proposals = 0;
      final seen = <String>{};
      for (final row in rows) {
        final id = row['calibration_id'];
        if (id is! String || !seen.add(id)) {
          return const Result.error(StorageFailure());
        }
        final original = originals[id];
        if (original == null || row['baseline'] != _signature(original)) {
          return const Result.error(ConflictFailure());
        }
        final draft = _decode(original, row['body']);
        if (draft.edits.isNotEmpty) {
          calibrations++;
          proposals += draft.edits.length;
        }
      }
      return Result.ok(DemoFuelDraftSummary(
        calibrationCount: calibrations, proposalCount: proposals,
      ));
    } on DatabaseException {
      return const Result.error(StorageFailure());
    } on FormatException {
      return const Result.error(StorageFailure());
    } on ArgumentError {
      return const Result.error(StorageFailure());
    }
  }

  @override
  Future<Result<FuelCalibrationDraft>> read(
    FuelCalibrationSnapshot original,
  ) async {
    try {
      final baseline = _baseline(original);
      if (baseline == null) return const Result.error(AuthorizationFailure());
      final row = await _row(_db, original.calibration.id);
      if (row == null) {
        return Result.ok(FuelCalibrationDraft(original: original));
      }
      if (row['baseline'] != baseline) {
        return const Result.error(ConflictFailure());
      }
      return Result.ok(_decode(original, row['body']));
    } on DatabaseException {
      return const Result.error(StorageFailure());
    } on FormatException {
      return const Result.error(StorageFailure());
    } on ArgumentError {
      return const Result.error(StorageFailure());
    }
  }

  @override
  Future<Result<void>> save(
    FuelCalibrationDraft expected,
    FuelCalibrationDraft next,
  ) async {
    try {
      final baseline = _baseline(expected.original);
      if (baseline == null || !identical(expected.original, next.original)) {
        return const Result.error(AuthorizationFailure());
      }
      final previous = _encode(expected);
      final replacement = _encode(next);
      final id = expected.original.calibration.id;
      return await _db.transaction<Result<void>>((tx) async {
        final row = await _row(tx, id);
        if (row == null) {
          if (expected.edits.isNotEmpty) {
            return const Result.error(ConflictFailure());
          }
          await tx.insert(_table, {
            'calibration_id': id, 'baseline': baseline, 'body': replacement,
          });
        } else {
          if (row['baseline'] != baseline || row['body'] != previous) {
            return const Result.error(ConflictFailure());
          }
          final count = await tx.update(
            _table, {'body': replacement},
            where: 'calibration_id = ? AND baseline = ? AND body = ?',
            whereArgs: [id, baseline, previous],
          );
          if (count != 1) throw const FormatException('Demo draft CAS failed.');
        }
        return const Result.ok(null);
      });
    } on DatabaseException {
      return const Result.error(StorageFailure());
    } on FormatException {
      return const Result.error(StorageFailure());
    } on ArgumentError {
      return const Result.error(StorageFailure());
    }
  }
}
