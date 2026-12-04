enum WorkKind { installation, maintenance, calibration }
enum WorkState { draft, completedLocally }

/// Provisional documentation checklist, not a certified installation SOP.
const installationChecklist = <String, String>{
  'identity': 'Identitas kendaraan dan GPS dicatat',
  'placement': 'Lokasi pemasangan dicatat',
  'connections': 'Hasil pemeriksaan sambungan dicatat',
  'configuration': 'Catatan kondisi atau pekerjaan konfigurasi eksternal dicatat',
};

const maintenanceTypes = <String, String>{
  'inspection': 'Inspeksi',
  'troubleshooting': 'Troubleshooting',
  'sim': 'Penggantian SIM',
  'replacement': 'Penggantian GPS',
  'sensor': 'Pemeriksaan sensor',
  'configuration': 'Dokumentasi konfigurasi eksternal',
  'other': 'Lainnya',
};

class InventoryReference {
  const InventoryReference({required this.id, required this.identifier, required this.site});
  final String id, identifier, site;
  Map<String, Object> toJson() => {'id': id, 'identifier': identifier, 'site': site};
  factory InventoryReference.fromJson(Map<String, dynamic> json) =>
      InventoryReference(id: json['id'] as String,
        identifier: json['identifier'] as String, site: json['site'] as String);
}

class DraftRevisionConflict implements Exception {
  const DraftRevisionConflict();
}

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
    this.revision = 0, this.vehicleReference, this.deviceReference,
    this.placement = '', this.configurationNotes = '', this.maintenanceType = '',
    this.symptoms = '', this.actionsTaken = '', this.resultNotes = '',
    Set<String> checkedItems = const {},
    this.rawCapacity = '', this.pendingVolume = '', this.pendingReading = '',
    this.structured = false,
  }) : points = List.unmodifiable(points), checkedItems = Set.unmodifiable(checkedItems);

  final String id, unit, device, notes, readingUnit;
  final WorkKind kind;
  final WorkState state;
  final DateTime createdAt, updatedAt;
  final double? tankCapacity;
  final List<CalibrationPoint> points;
  final int revision;
  final InventoryReference? vehicleReference, deviceReference;
  final String placement, configurationNotes, maintenanceType, symptoms, actionsTaken, resultNotes;
  final Set<String> checkedItems;
  final String rawCapacity, pendingVolume, pendingReading;
  final bool structured;

  WorkSession withRevision(int value) => _copy(revision: value);

  WorkSession complete(DateTime now) =>
      _copy(state: WorkState.completedLocally, updatedAt: now);

  WorkSession _copy({int? revision, WorkState? state, DateTime? updatedAt}) => WorkSession(
    id: id, kind: kind, createdAt: createdAt, updatedAt: updatedAt ?? this.updatedAt,
    unit: unit, device: device, notes: notes, state: state ?? this.state,
    tankCapacity: tankCapacity, readingUnit: readingUnit, points: points,
    revision: revision ?? this.revision, vehicleReference: vehicleReference,
    deviceReference: deviceReference, placement: placement,
    configurationNotes: configurationNotes, maintenanceType: maintenanceType,
    symptoms: symptoms, actionsTaken: actionsTaken, resultNotes: resultNotes,
    checkedItems: checkedItems, rawCapacity: rawCapacity,
    pendingVolume: pendingVolume, pendingReading: pendingReading, structured: structured,
  );

  Map<String, Object?> toJson() => {
    'id': id, 'kind': kind.name, 'state': state.name,
    'unit': unit, 'device': device, 'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'tankCapacity': tankCapacity, 'readingUnit': readingUnit,
    'points': points.map((p) => p.toJson()).toList(),
    'revision': revision, 'vehicleReference': vehicleReference?.toJson(),
    'deviceReference': deviceReference?.toJson(), 'placement': placement,
    'configurationNotes': configurationNotes, 'maintenanceType': maintenanceType,
    'symptoms': symptoms, 'actionsTaken': actionsTaken, 'resultNotes': resultNotes,
    'checkedItems': checkedItems.toList(), 'rawCapacity': rawCapacity,
    'pendingVolume': pendingVolume, 'pendingReading': pendingReading, 'structured': structured,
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
    revision: json['revision'] as int? ?? 0,
    vehicleReference: json['vehicleReference'] == null ? null :
      InventoryReference.fromJson(Map<String, dynamic>.from(json['vehicleReference'] as Map)),
    deviceReference: json['deviceReference'] == null ? null :
      InventoryReference.fromJson(Map<String, dynamic>.from(json['deviceReference'] as Map)),
    placement: json['placement'] as String? ?? '',
    configurationNotes: json['configurationNotes'] as String? ?? '',
    maintenanceType: json['maintenanceType'] as String? ?? '',
    symptoms: json['symptoms'] as String? ?? '',
    actionsTaken: json['actionsTaken'] as String? ?? '',
    resultNotes: json['resultNotes'] as String? ?? '',
    checkedItems: (json['checkedItems'] as List? ?? const []).cast<String>().toSet(),
    rawCapacity: json['rawCapacity'] as String? ?? '',
    pendingVolume: json['pendingVolume'] as String? ?? '',
    pendingReading: json['pendingReading'] as String? ?? '',
    structured: json['structured'] as bool? ?? false,
    points: (json['points'] as List).map((p) =>
        CalibrationPoint.fromJson(Map<String, dynamic>.from(p as Map))).toList(),
  );
}

/// Only local capture validation; does not claim compliance with a sensor
/// specification or a backend calibration algorithm.
enum WorkCompletionIssue { vehicleRequired, deviceRequired, vehicleMismatch, deviceMismatch, differentSite, notesRequired, placementRequired, configurationRequired, checklistRequired, maintenanceRequired, symptomsRequired, actionsRequired, resultRequired, pendingPoint, capacityInvalid, sensorUnitRequired, minimumPoints, pointInvalid, duplicateVolume }

List<WorkCompletionIssue> completionIssues(WorkSession session) {
  final errors = <WorkCompletionIssue>[];
  if (session.unit.trim().isEmpty) errors.add(WorkCompletionIssue.vehicleRequired);
  if (session.device.trim().isEmpty) errors.add(WorkCompletionIssue.deviceRequired);
  final vehicle = session.vehicleReference, device = session.deviceReference;
  if (vehicle != null && vehicle.identifier != session.unit) {
    errors.add(WorkCompletionIssue.vehicleMismatch);
  }
  if (device != null && device.identifier != session.device) {
    errors.add(WorkCompletionIssue.deviceMismatch);
  }
  if (vehicle != null && device != null &&
      vehicle.site.trim().toUpperCase() != device.site.trim().toUpperCase()) {
    errors.add(WorkCompletionIssue.differentSite);
  }
  if (session.kind != WorkKind.calibration) {
    if (session.notes.trim().isEmpty) errors.add(WorkCompletionIssue.notesRequired);
    if (session.structured && session.kind == WorkKind.installation) {
      if (session.placement.trim().isEmpty) errors.add(WorkCompletionIssue.placementRequired);
      if (session.configurationNotes.trim().isEmpty) errors.add(WorkCompletionIssue.configurationRequired);
      if (!session.checkedItems.containsAll(installationChecklist.keys)) {
        errors.add(WorkCompletionIssue.checklistRequired);
      }
    }
    if (session.structured && session.kind == WorkKind.maintenance) {
      if (!maintenanceTypes.containsKey(session.maintenanceType)) errors.add(WorkCompletionIssue.maintenanceRequired);
      if (session.symptoms.trim().isEmpty) errors.add(WorkCompletionIssue.symptomsRequired);
      if (session.actionsTaken.trim().isEmpty) errors.add(WorkCompletionIssue.actionsRequired);
      if (session.resultNotes.trim().isEmpty) errors.add(WorkCompletionIssue.resultRequired);
    }
    return errors;
  }
  if (session.pendingVolume.trim().isNotEmpty || session.pendingReading.trim().isNotEmpty) {
    errors.add(WorkCompletionIssue.pendingPoint);
  }
  final capacity = session.tankCapacity;
  if (capacity == null || !capacity.isFinite || capacity <= 0) {
    errors.add(WorkCompletionIssue.capacityInvalid);
  }
  if (session.readingUnit.trim().isEmpty) errors.add(WorkCompletionIssue.sensorUnitRequired);
  if (session.points.length < 2) errors.add(WorkCompletionIssue.minimumPoints);
  final volumes = <double>{};
  for (final p in session.points) {
    if (!p.volume.isFinite || !p.reading.isFinite || p.volume < 0 ||
        (capacity != null && p.volume > capacity)) {
      errors.add(WorkCompletionIssue.pointInvalid);
      break;
    }
    if (!volumes.add(p.volume)) {
      errors.add(WorkCompletionIssue.duplicateVolume);
      break;
    }
  }
  return errors;
}

/// Legacy compatibility for the existing demo repository and regression tests.
List<String> validateCompletion(WorkSession session) => completionIssues(session)
    .map((issue) => switch (issue) {
      WorkCompletionIssue.vehicleRequired => 'Identitas kendaraan wajib diisi.',
      WorkCompletionIssue.deviceRequired => 'Identitas perangkat wajib diisi.',
      WorkCompletionIssue.vehicleMismatch => 'Referensi kendaraan tidak sesuai identitas.',
      WorkCompletionIssue.deviceMismatch => 'Referensi GPS tidak sesuai identitas.',
      WorkCompletionIssue.differentSite => 'Kendaraan dan GPS contoh berasal dari site berbeda. Periksa pilihan.',
      WorkCompletionIssue.notesRequired => 'Catat hasil pekerjaan.',
      WorkCompletionIssue.placementRequired => 'Catat lokasi pemasangan.',
      WorkCompletionIssue.configurationRequired => 'Catat kondisi konfigurasi eksternal atau alasan tidak relevan.',
      WorkCompletionIssue.checklistRequired => 'Lengkapi checklist dokumentasi lokal.',
      WorkCompletionIssue.maintenanceRequired => 'Pilih jenis maintenance.',
      WorkCompletionIssue.symptomsRequired => 'Catat kondisi awal.',
      WorkCompletionIssue.actionsRequired => 'Catat tindakan yang dilakukan.',
      WorkCompletionIssue.resultRequired => 'Catat hasil pemeriksaan.',
      WorkCompletionIssue.pendingPoint => 'Tambahkan atau kosongkan titik yang belum dicatat.',
      WorkCompletionIssue.capacityInvalid => 'Kapasitas tangki harus positif.',
      WorkCompletionIssue.sensorUnitRequired => 'Satuan sensor wajib diisi.',
      WorkCompletionIssue.minimumPoints => 'Catat minimal dua titik untuk review lokal.',
      WorkCompletionIssue.pointInvalid => 'Titik pengukuran tidak valid atau volume di luar kapasitas.',
      WorkCompletionIssue.duplicateVolume => 'Volume pengukuran duplikat. Periksa kembali catatan.',
    }).toList();
