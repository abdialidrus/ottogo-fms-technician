import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/generated/app_localizations_id.dart';
import 'package:flutter/material.dart';

import '../../../domain/work_session.dart';

String kindLabel(WorkKind kind, {AppLocalizations? strings}) {
  final l10n = strings ?? AppLocalizationsId();
  return switch (kind) {
  WorkKind.installation => l10n.kindInstallation,
  WorkKind.maintenance => l10n.kindMaintenance,
  WorkKind.calibration => l10n.kindCalibration,
  };
}

IconData kindIcon(WorkKind kind) => switch (kind) {
  WorkKind.installation => Icons.electrical_services_outlined,
  WorkKind.maintenance => Icons.build_outlined,
  WorkKind.calibration => Icons.local_gas_station_outlined,
};
