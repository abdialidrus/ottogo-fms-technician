import 'package:flutter/material.dart';

import '../../../domain/work_session.dart';

String kindLabel(WorkKind kind) => switch (kind) {
  WorkKind.installation => 'Instalasi GPS',
  WorkKind.maintenance => 'Maintenance',
  WorkKind.calibration => 'Kalibrasi BBM',
};

IconData kindIcon(WorkKind kind) => switch (kind) {
  WorkKind.installation => Icons.electrical_services_outlined,
  WorkKind.maintenance => Icons.build_outlined,
  WorkKind.calibration => Icons.local_gas_station_outlined,
};
