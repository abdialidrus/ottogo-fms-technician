import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/device_assignment.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/presentation/assignment_history_view.dart';

void main() {
  final workspace=VehicleWorkspace(account:MasterScope(origin:'https://example.invalid',
    accountId:'a',scopeKey:'s'),organizationId:'org');
  final history=DeviceAssignmentHistory(identity:HistoryIdentity(workspace:workspace,
    encodedVehicleId:'v',numericVehicleId:1,numericOrganizationId:2),
    records:[DeviceAssignmentRecord(id:3,vehicleId:1,deviceId:4,organizationId:2,
      active:true,deviceActive:false,assignedAt:DateTime.utc(2026),unassignedAt:null,
      deviceModel:'Synthetic GPS',deviceExternalId:'000123',deviceSimNumber:'000456')],
    fetchedAt:DateTime.utc(2026));
  for(final size in const [Size(320,640),Size(768,1024),Size(1024,1366)]) {
    for(final scale in [1.0,2.0]) {
      testWidgets('history portrait ${size.width} at ${scale}x',(tester) async {
        tester.view.devicePixelRatio=1;
        tester.view.physicalSize=size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(MaterialApp(builder:(context,child)=>MediaQuery(
          data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),child:child!),
          home:Scaffold(body:AssignmentHistoryView(history:history))));
        await tester.pumpAndSettle();
        expect(find.text('Riwayat pemasangan GPS'),findsOneWidget);
        await tester.scrollUntilVisible(find.text('Synthetic GPS'),100);
        expect(find.text('Synthetic GPS'),findsOneWidget);
        expect(find.text('000456'),findsNothing);
        expect(tester.takeException(),isNull);
      });
    }
  }
}
