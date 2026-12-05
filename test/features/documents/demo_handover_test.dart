import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/features/documents/data/fake_document_repository.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_models.dart';
import 'package:ottogo_fms_technician/features/documents/domain/document_usecases.dart';
import 'package:ottogo_fms_technician/features/documents/domain/demo_handover.dart';

Future<DemoHandoverDraft> draft(String id) async =>
  DemoHandoverDraft.start((await GetBastDetail(FakeDocumentRepository())(id) as Ok<BastDetail>).value);
DemoHandoverDraft unwrap(Result<DemoHandoverDraft> value) =>
  (value as Ok<DemoHandoverDraft>).value;
DemoStrokeSample sample() => DemoStrokeSample([[(100, 100), (200, 200)]]);
DemoHandoverDraft ready(DemoHandoverDraft value) {
  for (final slot in value.bast.signers) {
    if (value.mayCapture(slot)) value = unwrap(value.capture(slot, sample()));
  }
  return unwrap(value.acknowledge(installation:true,handover:true,note:false));
}

void main() {
  test('FINAL and denied parent cannot capture or handover', () async {
    for (final id in ['DEMO-BAST-005','DEMO-BAST-006','DEMO-BAST-007']) {
      final d = await draft(id);
      expect(d.editable,isFalse);
      expect(d.capture(d.bast.signers.first,sample()),isA<Err<DemoHandoverDraft>>());
      expect(d.acknowledge(installation:true,handover:true,note:false),isA<Err<DemoHandoverDraft>>());
    }
  });
  test('recorded signatures cannot be overwritten or cleared', () async {
    final d = await draft('DEMO-BAST-002');
    final slot = d.bast.signers.last;
    expect(d.signed(slot),isTrue);
    expect(d.capture(slot,sample()),isA<Err<DemoHandoverDraft>>());
    expect(d.clearCapture(slot),isA<Err<DemoHandoverDraft>>());
    expect(ready(d).blockers,isEmpty);
  });
  test('extra signer required and foreign slot rejected', () async {
    var d = await draft('DEMO-BAST-003');
    final other = await draft('DEMO-BAST-001');
    expect(d.capture(other.bast.signers.first,sample()),isA<Err<DemoHandoverDraft>>());
    for (final slot in d.bast.signers.take(2)) {
      d = unwrap(d.capture(slot,sample()));
    }
    expect(d.blockers,contains(DemoHandoverBlock.missingSignature));
    expect(ready(d).blockers,isEmpty);
  });
  test('restricted fill invalidates capture and acknowledgements; meter deferred', () async {
    var d = ready(await draft('DEMO-BAST-004'));
    final row = d.bast.vehicles.single;
    expect(d.fill(row,TechnicalField.unit),isA<Err<DemoHandoverDraft>>());
    expect(d.fill(row,TechnicalField.meter),isA<Err<DemoHandoverDraft>>());
    expect(d.blockers,contains(DemoHandoverBlock.missingTechnicalField));
    d = unwrap(d.fill(row,TechnicalField.engine));
    expect(d.captures,isEmpty);
    expect(d.handover,isFalse);
    expect(row.values[TechnicalField.engine],isNull);
    expect(d.fills[(row.id,TechnicalField.engine)],'DEMO-FILL-ENGINE');
    expect(ready(d).blockers,isEmpty);
  });
  test('sample requires movement and bounded coordinates', () {
    expect(DemoStrokeSample([[(1,1)]]).valid,isFalse);
    expect(DemoStrokeSample([[(1,1),(2000,2)]]).valid,isFalse);
    expect(DemoStrokeSample([List.filled(2049,(1,1))]).valid,isFalse);
    expect(sample().valid,isTrue);
  });
  test('review minimum 10 seconds and single use', () async {
    final d = ready(await draft('DEMO-BAST-001'));
    var now = Duration.zero;
    final gate = DemoReviewGate(() => now);
    expect(gate.begin(d),isTrue);
    now = const Duration(milliseconds:9999);
    expect(gate.confirm(d),isA<Err<DemoFinalizationIntent>>());
    now = const Duration(seconds:10);
    expect(gate.confirm(d),isA<Ok<DemoFinalizationIntent>>());
    expect(gate.confirm(d),isA<Err<DemoFinalizationIntent>>());
    expect(d.bast.status,BastStatus.draft);
  });
  test('new review identity or lifecycle invalidation resets permission', () async {
    final d = ready(await draft('DEMO-BAST-001'));
    var now = Duration.zero;
    final gate = DemoReviewGate(() => now)..begin(d);
    now = const Duration(seconds:20);
    final changed = unwrap(d.acknowledge(installation:true,handover:true,note:true));
    expect(gate.confirm(changed),isA<Err<DemoFinalizationIntent>>());
    gate.invalidate();
    expect(gate.confirm(d),isA<Err<DemoFinalizationIntent>>());
    expect(gate.begin(changed),isTrue);
    expect(gate.remaining(changed),DemoReviewGate.minimum);
  });
}
