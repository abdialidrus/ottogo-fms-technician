enum WorkKind { installation, maintenance, calibration }
enum WorkState { draft, completedLocally }

class CalibrationPoint {
  const CalibrationPoint({required this.volume, required this.reading});
  final double volume;
  final double reading;
  Map<String, Object> toJson() => {'volume': volume, 'reading': reading};
  factory CalibrationPoint.fromJson(Map<String, dynamic> json) =>
      CalibrationPoint(volume: (json['volume'] as num).toDouble(),
          reading: (json['reading'] as num).toDouble());
}

class WorkSession {
  WorkSession({
    required this.id, required this.kind, required this.createdAt,
    required this.updatedAt, this.unit = '', this.device = '',
    this.notes = '', this.state = WorkState.draft,
    this.tankCapacity, this.readingUnit = '', List<CalibrationPoint> points = const [],
  }) : points = List.unmodifiable(points);

  final String id, unit, device, notes, readingUnit;
  final WorkKind kind;
  final WorkState state;
  final DateTime createdAt, updatedAt;
  final double? tankCapacity;
  final List<CalibrationPoint> points;

  WorkSession complete(DateTime now) => WorkSession(
    id: id, kind: kind, createdAt: createdAt, updatedAt: now,
    unit: unit, device: device, notes: notes, state: WorkState.completedLocally,
    tankCapacity: tankCapacity, readingUnit: readingUnit, points: points,
  );

  Map<String, Object?> toJson() => {
    'id': id, 'kind': kind.name, 'state': state.name,
    'unit': unit, 'device': device, 'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'tankCapacity': tankCapacity, 'readingUnit': readingUnit,
    'points': points.map((p) => p.toJson()).toList(),
  };

  factory WorkSession.fromJson(Map<String, dynamic> json) => WorkSession(
    id: json['id'] as String, kind: WorkKind.values.byName(json['kind'] as String),
    state: WorkState.values.byName(json['state'] as String),
    unit: json['unit'] as String, device: json['device'] as String,
    notes: json['notes'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    tankCapacity: (json['tankCapacity'] as num?)?.toDouble(),
    readingUnit: json['readingUnit'] as String,
    points: (json['points'] as List).map((p) =>
        CalibrationPoint.fromJson(Map<String, dynamic>.from(p as Map))).toList(),
  );
}

/// Only local capture validation; does not claim compliance with a sensor
/// specification or a backend calibration algorithm.
List<String> validateCompletion(WorkSession session) {
  final errors = <String>[];
  if (session.unit.trim().isEmpty) errors.add('Identitas kendaraan wajib diisi.');
  if (session.device.trim().isEmpty) errors.add('Identitas perangkat wajib diisi.');
  if (session.kind != WorkKind.calibration) {
    if (session.notes.trim().isEmpty) errors.add('Catat hasil pekerjaan.');
    return errors;
  }
  final capacity = session.tankCapacity;
  if (capacity == null || !capacity.isFinite || capacity <= 0) {
    errors.add('Kapasitas tangki harus positif.');
  }
  if (session.readingUnit.trim().isEmpty) errors.add('Satuan sensor wajib diisi.');
  if (session.points.length < 2) errors.add('Catat minimal dua titik untuk review lokal.');
  final volumes = <double>{};
  for (final p in session.points) {
    if (!p.volume.isFinite || !p.reading.isFinite || p.volume < 0 ||
        (capacity != null && p.volume > capacity)) {
      errors.add('Titik pengukuran tidak valid atau volume di luar kapasitas.');
      break;
    }
    if (!volumes.add(p.volume)) {
      errors.add('Volume pengukuran duplikat. Periksa kembali catatan.');
      break;
    }
  }
  return errors;
}
