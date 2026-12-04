import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';
import 'package:ottogo_fms_technician/domain/work_repository.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/presentation/adaptive_layout.dart';
import 'package:ottogo_fms_technician/presentation/app.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';
import 'package:ottogo_fms_technician/features/inventory/data/repositories/legacy_demo_inventory_reader.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/usecases/load_demo_inventory.dart';
import 'package:ottogo_fms_technician/features/inventory/presentation/cubit/inventory_cubit.dart';
import 'package:ottogo_fms_technician/features/work_sessions/data/legacy_demo_work_repository.dart';
import 'package:ottogo_fms_technician/features/work_sessions/domain/demo_work_usecases.dart';
import 'package:ottogo_fms_technician/features/work_sessions/presentation/bloc/demo_work_bloc.dart';
import 'package:ottogo_fms_technician/presentation/inventory_screen.dart';

class _WorkRepo implements WorkRepository {
  @override
  Future<List<WorkSession>> list() async => [];
  @override
  Future<List<PendingOperation>> pending() async => [];
  @override
  Future<void> saveDraft(WorkSession session) async => throw StateError('Read-only fixture');
  @override
  Future<void> complete(WorkSession session) async => throw StateError('Read-only fixture');
}
class _InventoryRepo implements InventoryRepository {
  @override
  Future<List<InventoryEntry>> list() async => [
    InventoryEntry(id:'demo', kind:InventoryKind.device, identifier:'DEMO-GPS-001',
      site:'DEMO SITE',label:'Synthetic GPS',updatedAt:DateTime.utc(2026)),
  ];
  @override
  Future<void> save(InventoryEntry entry) async => throw StateError('Read-only fixture');
}
Widget _shell(double scale, {Locale locale = const Locale('id')}) => BlocProvider(
  create: (_) {
    final repository = LegacyDemoWorkRepository(_WorkRepo());
    final bloc = DemoWorkBloc(
      load: LoadDemoWork(repository), save: SaveDemoWork(repository),
    );
    unawaited(bloc.refresh());
    return bloc;
  },
  child: BlocProvider(
    create: (_) {
      final cubit = InventoryCubit(
        LoadDemoInventory(LegacyDemoInventoryReader(_InventoryRepo())),
      );
      unawaited(cubit.refresh());
      return cubit;
    },
    child: MaterialApp(theme:technicianTheme(), locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales, builder:(context,child) =>
      MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),
        child:child!),home:const TechnicianShell()),
  ),
);

void _viewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
}
void main() {
  test('width classes and actual inner-width card layout', () {
    expect(TechnicianLayout.widthClass(599),LayoutWidth.compact);
    expect(TechnicianLayout.widthClass(600),LayoutWidth.medium);
    expect(TechnicianLayout.widthClass(839),LayoutWidth.medium);
    expect(TechnicianLayout.widthClass(840),LayoutWidth.expanded);
    expect(TechnicianLayout.cardColumns(600,1),2);
    expect(TechnicianLayout.cardColumns(900,2),1);
    expect(TechnicianLayout.useRail(768,1024,1),true);
    expect(TechnicianLayout.useRail(768,500,1),false);
    expect(TechnicianLayout.useRail(1024,1366,2),false);
  });

  for (final size in const [Size(320,640),Size(360,800),Size(390,844),
    Size(600,960),Size(768,1024),Size(820,1180),Size(1024,1366)]) {
    for (final scale in [1.0,1.3,2.0]) {
      testWidgets('shell layout ${size.width}x${size.height} at ${scale}x', (tester) async {
        _viewport(tester,size);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(_shell(scale));
        await tester.pumpAndSettle();
        final rail = TechnicianLayout.useRail(size.width,size.height,scale);
        expect(find.byType(NavigationRail),rail ? findsOneWidget : findsNothing);
        expect(find.byType(NavigationBar),rail ? findsNothing : findsOneWidget);
        expect(find.text('Scan perangkat'),findsOneWidget);
        expect(tester.takeException(),isNull);
      });
    }
  }

  testWidgets('English dashboard labels at narrow viewport', (tester) async {
    _viewport(tester, const Size(320,640));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_shell(2, locale: const Locale('en')));
    await tester.pumpAndSettle();
    expect(find.text('Scan device'), findsOneWidget);
    expect(find.text('GPS installation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected GPS tab and search survive phone-to-tablet resize', (tester) async {
    _viewport(tester,const Size(390,844));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_shell(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPS'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'DEMO-GPS');
    await tester.pumpAndSettle();
    _viewport(tester,const Size(820,1180));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail),findsOneWidget);
    expect(find.byType(InventoryScreen),findsOneWidget);
    final field=tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text,'DEMO-GPS');
    expect(tester.takeException(),isNull);
  });

  testWidgets('constrained form stays within max width and fills available height', (tester) async {
    _viewport(tester,const Size(1024,1366));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key=ValueKey('form');
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:AdaptiveContent(
      maxWidth:TechnicianLayout.formMaxWidth,child:ColoredBox(key:key,color:Colors.white)))));
    expect(tester.getSize(find.byKey(key)).width,720);
    expect(tester.getSize(find.byKey(key)).height,1366);
    expect(tester.takeException(),isNull);
  });
}
