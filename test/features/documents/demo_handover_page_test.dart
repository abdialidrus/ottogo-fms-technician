import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_handover.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/cubit/demo_handover_cubit.dart';
import 'package:ottogo_fms_technician/features/documents/presentation/demo_signature_canvas.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations.dart';

Widget host(Widget child) => MaterialApp(
  locale:const Locale('en'),
  localizationsDelegates:AppLocalizations.localizationsDelegates,
  supportedLocales:AppLocalizations.supportedLocales,
  home:Scaffold(body:child),
);

Future<BastDetail> selected() async =>
  (await GetBastDetail(FakeDocumentRepository())('DEMO-BAST-002') as Ok<BastDetail>).value;

void main() {
  testWidgets('canvas rejects empty and tap-only capture, saves a bounded stroke', (tester) async {
    DemoStrokeSample? captured;
    await tester.pumpWidget(host(Builder(builder:(context) => TextButton(
      onPressed: () async { captured = await showDemoStrokeCanvas(context); },
      child:const Text('Open'),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton,'Save test strokes');
    expect(tester.widget<FilledButton>(save).onPressed,isNull);
    final pad = find.byKey(const ValueKey('demo-stroke-pad'));
    await tester.tap(pad);
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed,isNull);
    final center = tester.getCenter(pad);
    final gesture = await tester.startGesture(center - const Offset(30,20));
    await gesture.moveBy(const Offset(60,40));
    await gesture.up();
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed,isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(captured?.valid,isTrue);
  });

  testWidgets('clear and cancel do not return sample', (tester) async {
    DemoStrokeSample? captured;
    await tester.pumpWidget(host(Builder(builder:(context) => TextButton(
      onPressed: () async { captured = await showDemoStrokeCanvas(context); },
      child:const Text('Open'),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final pad = find.byKey(const ValueKey('demo-stroke-pad'));
    await tester.drag(pad,const Offset(40,20));
    await tester.pump();
    await tester.tap(find.text('Clear canvas'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Save test strokes')).onPressed,isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(captured,isNull);
  });

  test('Cubit rejects stale capture identity and accepts only a matching one-use intent', () async {
    final cubit = DemoHandoverCubit(await selected());
    addTearDown(cubit.close);
    final original = cubit.state.draft;
    final slot = original.bast.signers.first;
    cubit.acknowledge(installation:true,handover:false,note:false);
    final sample = DemoStrokeSample([[(10,10),(100,100)]]);
    cubit.capture(original,slot,sample);
    expect(cubit.state.draft.captures,isEmpty);
    cubit.capture(cubit.state.draft,slot,sample);
    cubit.acknowledge(installation:true,handover:true,note:false);
    final ready = cubit.state.draft;
    var now = Duration.zero;
    final gate = DemoReviewGate(() => now);
    expect(gate.begin(ready),isTrue);
    now = const Duration(seconds:10);
    final intent = (gate.confirm(ready) as Ok<DemoFinalizationIntent>).value;
    cubit.acknowledge(installation:true,handover:true,note:true);
    expect(cubit.accept(intent),isFalse);
    expect(gate.begin(cubit.state.draft),isTrue);
    now += const Duration(seconds:10);
    final current = (gate.confirm(cubit.state.draft) as Ok<DemoFinalizationIntent>).value;
    expect(cubit.accept(current),isTrue);
    expect(cubit.accept(current),isFalse);
    cubit.clearCapture(slot);
    expect(cubit.state.intent,same(current));
    expect(cubit.state.draft.bast.status,BastStatus.draft);
  });
}
