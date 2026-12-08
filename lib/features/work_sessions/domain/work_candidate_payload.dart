import 'work_candidate_identity.dart';

enum CandidateWorkKind { installation, maintenance, calibration }
enum WorkChecklistAnswer { recorded, notApplicable, incomplete }
enum WorkMaintenanceCategory { inspection, troubleshooting, replacement, sensor, other }

final class WorkChecklistEntry {
  WorkChecklistEntry({required String key, required this.answer, String reason = ''})
    : key = WorkCandidateLimits.id(key),
      reason = WorkCandidateLimits.text(reason) {
    if (answer == WorkChecklistAnswer.notApplicable && reason.trim().isEmpty) {
      throw ArgumentError('Missing checklist reason.');
    }
  }

  final String key, reason;
  final WorkChecklistAnswer answer;
  int get logicalBytes => WorkCandidateLimits.measure([key, reason], allowance: 32);
}

sealed class CandidateWorkPayload {
  const CandidateWorkPayload();
  CandidateWorkKind get kind;
  int get logicalBytes;
  @override
  String toString() => 'CandidateWorkPayload(redacted)';
}

final class InstallationWorkPayload extends CandidateWorkPayload {
  InstallationWorkPayload({required String checklistVersion,
    required Iterable<WorkChecklistEntry> checklist, String placement = '',
    String connections = '', String notes = '', String externalDocumentation = ''})
    : checklistVersion = WorkCandidateLimits.id(checklistVersion),
      checklist = _checklist(checklist),
      placement = WorkCandidateLimits.text(placement),
      connections = WorkCandidateLimits.text(connections),
      notes = WorkCandidateLimits.text(notes),
      externalDocumentation = WorkCandidateLimits.text(externalDocumentation);

  static List<WorkChecklistEntry> _checklist(Iterable<WorkChecklistEntry> entries) {
    final byKey = <String, WorkChecklistEntry>{};
    for (final entry in entries) {
      if (byKey.length >= WorkCandidateLimits.maxChecklist ||
          byKey.containsKey(entry.key)) {
        throw ArgumentError('Invalid work checklist count or identity.');
      }
      byKey[entry.key] = entry;
    }
    final keys = byKey.keys.toList()..sort();
    return List.unmodifiable(keys.map((key) => byKey[key]!));
  }

  final String checklistVersion, placement, connections, notes, externalDocumentation;
  final List<WorkChecklistEntry> checklist;
  @override
  CandidateWorkKind get kind => CandidateWorkKind.installation;
  @override
  int get logicalBytes => WorkCandidateLimits.measure(
    [checklistVersion, placement, connections, notes, externalDocumentation],
    allowance: 96) + checklist.fold<int>(0, (sum, e) => sum + e.logicalBytes);
}

final class MaintenanceWorkPayload extends CandidateWorkPayload {
  MaintenanceWorkPayload({this.category, String condition = '', String actions = '',
    String result = ''})
    : condition = WorkCandidateLimits.text(condition),
      actions = WorkCandidateLimits.text(actions),
      result = WorkCandidateLimits.text(result);

  final WorkMaintenanceCategory? category;
  final String condition, actions, result;
  @override
  CandidateWorkKind get kind => CandidateWorkKind.maintenance;
  @override
  int get logicalBytes => WorkCandidateLimits.measure(
    [condition, actions, result], allowance: 64);
}

/// Raw unfinished values are not parsed into authoritative measurements.
final class CalibrationWorkPayload extends CandidateWorkPayload {
  CalibrationWorkPayload({String notes = '', String pendingVolume = '',
    String pendingReading = '', String pendingCapacity = ''})
    : notes = WorkCandidateLimits.text(notes),
      pendingVolume = WorkCandidateLimits.text(pendingVolume),
      pendingReading = WorkCandidateLimits.text(pendingReading),
      pendingCapacity = WorkCandidateLimits.text(pendingCapacity);

  final String notes, pendingVolume, pendingReading, pendingCapacity;
  bool get hasPendingInput => pendingVolume.isNotEmpty ||
      pendingReading.isNotEmpty || pendingCapacity.isNotEmpty;
  @override
  CandidateWorkKind get kind => CandidateWorkKind.calibration;
  @override
  int get logicalBytes => WorkCandidateLimits.measure(
    [notes, pendingVolume, pendingReading, pendingCapacity], allowance: 64);
}
