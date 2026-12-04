import '../domain/fuel_calibration.dart';
import '../domain/work_session.dart';
import 'generated/app_localizations.dart';

String completionIssueLabel(WorkCompletionIssue issue, AppLocalizations strings) => switch (issue) {
  WorkCompletionIssue.vehicleRequired => strings.workIssueVehicleRequired,
  WorkCompletionIssue.deviceRequired => strings.workIssueDeviceRequired,
  WorkCompletionIssue.vehicleMismatch => strings.workIssueVehicleMismatch,
  WorkCompletionIssue.deviceMismatch => strings.workIssueDeviceMismatch,
  WorkCompletionIssue.differentSite => strings.workIssueDifferentSite,
  WorkCompletionIssue.notesRequired => strings.workIssueNotesRequired,
  WorkCompletionIssue.placementRequired => strings.workIssuePlacementRequired,
  WorkCompletionIssue.configurationRequired => strings.workIssueConfigurationRequired,
  WorkCompletionIssue.checklistRequired => strings.workIssueChecklistRequired,
  WorkCompletionIssue.maintenanceRequired => strings.workIssueMaintenanceRequired,
  WorkCompletionIssue.symptomsRequired => strings.workIssueSymptomsRequired,
  WorkCompletionIssue.actionsRequired => strings.workIssueActionsRequired,
  WorkCompletionIssue.resultRequired => strings.workIssueResultRequired,
  WorkCompletionIssue.pendingPoint => strings.workIssuePendingPoint,
  WorkCompletionIssue.capacityInvalid => strings.workIssueCapacityInvalid,
  WorkCompletionIssue.sensorUnitRequired => strings.workIssueSensorUnitRequired,
  WorkCompletionIssue.minimumPoints => strings.workIssueMinimumPoints,
  WorkCompletionIssue.pointInvalid => strings.workIssuePointInvalid,
  WorkCompletionIssue.duplicateVolume => strings.workIssueDuplicateVolume,
};

String fuelWarningLabel(FuelDraftWarning warning, AppLocalizations strings) => switch (warning) {
  FuelDraftWarning.capacity => strings.fuelWarningCapacity,
  FuelDraftWarning.range => strings.fuelWarningRange,
  FuelDraftWarning.duplicateMv => strings.fuelWarningDuplicateMv,
  FuelDraftWarning.direction => strings.fuelWarningDirection,
};

String checklistLabel(String key, AppLocalizations strings) => switch (key) {
  'identity' => strings.checkIdentity,
  'placement' => strings.checkPlacement,
  'connections' => strings.checkConnections,
  'configuration' => strings.checkConfiguration,
  _ => throw ArgumentError('Unknown checklist key.'),
};

String maintenanceLabel(String key, AppLocalizations strings) => switch (key) {
  'inspection' => strings.maintenanceInspection,
  'troubleshooting' => strings.maintenanceTroubleshooting,
  'sim' => strings.maintenanceSim,
  'replacement' => strings.maintenanceReplacement,
  'sensor' => strings.maintenanceSensor,
  'configuration' => strings.maintenanceConfiguration,
  'other' => strings.maintenanceOther,
  _ => throw ArgumentError('Unknown maintenance key.'),
};

/// Preserve the exact round-trippable numeric representation; only change the
/// decimal separator for display, without grouping, rounding or changing input.
String measurementLabel(num value, String languageCode) {
  final raw = value.toString();
  return languageCode == 'id' ? raw.replaceFirst('.', ',') : raw;
}
