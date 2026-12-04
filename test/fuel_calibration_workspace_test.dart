import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';
import 'package:ottogo_fms_technician/domain/fuel_calibration.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/presentation/fuel_calibration_workspace.dart';

FuelCalibrationDraft fixture(){
  final scope=VehicleWorkspace(account:MasterScope(origin:'https://example.invalid',accountId:'a',scopeKey:'s'),organizationId:'o');
  final date=DateTime.utc(2026);
  final point=FuelCalibrationPoint(id:'p',calibrationId:'c',mv:1200,liters:12.5,active:true,createdAt:date);
  final calibration=FuelCalibration(id:'c',vehicleId:'v',
    vehicle:const CalibrationVehicleSummary(id:'v',organizationId:'o',active:true,plateNumber:'DEMO'),
    tankCapacityL:120.5,active:true,createdAt:date,points:[point]);
  return FuelCalibrationDraft(original:FuelCalibrationSnapshot(workspace:scope,calibration:calibration,
    points:[point],fetchedAt:date));
}

void main(){
  for(final size in const [Size(320,640),Size(390,844),Size(768,1024),Size(1024,1366)]){
    for(final scale in [1.0,2.0]){
      testWidgets('fuel workspace ${size.width} at ${scale}x',(tester) async {
        tester.view.devicePixelRatio=1;
        tester.view.physicalSize=size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var draft=fixture();
        await tester.pumpWidget(MaterialApp(locale:const Locale('id'),localizationsDelegates:AppLocalizations.localizationsDelegates,
          supportedLocales:AppLocalizations.supportedLocales,builder:(context,child)=>MediaQuery(
          data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),child:child!),
          home:Scaffold(body:StatefulBuilder(builder:(context,setState)=>FuelCalibrationWorkspace(
            draft:draft,onChanged:(v)=>setState(()=>draft=v))))));
        await tester.pumpAndSettle();
        expect(find.text('Kalibrasi bahan bakar'),findsOneWidget);
        final add=find.text('Tambah titik lokal');
        await tester.scrollUntilVisible(add,150);
        await tester.tap(add);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0),'1500');
        await tester.enterText(find.byType(TextFormField).at(1),'20,5');
        await tester.tap(find.text('Catat lokal'));
        await tester.pumpAndSettle();
        expect(draft.additions.single.liters,20.5);
        expect(draft.original.points.single.liters,12.5);
        expect(tester.takeException(),isNull);
      });
    }
  }
  testWidgets('English workspace keeps precise values and accepts comma input', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var draft = fixture();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: StatefulBuilder(builder: (context, setState) =>
        FuelCalibrationWorkspace(draft: draft, onChanged: (value) => setState(() => draft = value)))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Fuel calibration'), findsOneWidget);
    final add = find.text('Add local point');
    await tester.scrollUntilVisible(add, 150);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '1500');
    await tester.enterText(find.byType(TextFormField).at(1), '20,500001');
    await tester.tap(find.text('Record locally'));
    await tester.pumpAndSettle();
    expect(draft.additions.single.liters, 20.500001);
    expect(draft.original.points.single.liters, 12.5);
    expect(tester.takeException(), isNull);
  });

}
