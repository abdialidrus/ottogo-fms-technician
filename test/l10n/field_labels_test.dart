import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/domain/fuel_calibration.dart';
import 'package:ottogo_fms_technician/l10n/field_labels.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations_id.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations_en.dart';

void main() {
  test('every typed completion issue has both labels', () {
    final id = AppLocalizationsId();
    final en = AppLocalizationsEn();
    for (final issue in WorkCompletionIssue.values) {
      expect(completionIssueLabel(issue,id), isNotEmpty);
      expect(completionIssueLabel(issue,en), isNotEmpty);
      expect(completionIssueLabel(issue,id), isNot(completionIssueLabel(issue,en)));
    }
  });
  test('all persisted checklist and maintenance keys preserve Indonesian labels', () {
    final id = AppLocalizationsId();
    final en = AppLocalizationsEn();
    for (final entry in installationChecklist.entries) {
      expect(checklistLabel(entry.key,id), entry.value);
      expect(checklistLabel(entry.key,en), isNotEmpty);
    }
    for (final entry in maintenanceTypes.entries) {
      expect(maintenanceLabel(entry.key,id), entry.value);
      expect(maintenanceLabel(entry.key,en), isNotEmpty);
    }
  });
  test('typed warnings have distinct translations', () {
    for (final warning in FuelDraftWarning.values) {
      expect(fuelWarningLabel(warning,AppLocalizationsId()), isNotEmpty);
      expect(fuelWarningLabel(warning,AppLocalizationsEn()), isNotEmpty);
      expect(fuelWarningLabel(warning,AppLocalizationsId()), isNot(fuelWarningLabel(warning,AppLocalizationsEn())));
    }
  });
  test('measurement display changes decimal separator without rounding', () {
    for (final value in <num>[12.500001, -0.0, 1.23456789e-12, 1200]) {
      final id = measurementLabel(value,'id');
      expect(num.parse(id.replaceFirst(',', '.')), value);
      expect(measurementLabel(value,'en'), value.toString());
    }
  });
  test('legacy validation preserves order and wording through typed codes', () {
    final date = DateTime.utc(2026);
    final session = WorkSession(id:'demo',kind:WorkKind.installation,createdAt:date,updatedAt:date,structured:true);
    expect(completionIssues(session), [WorkCompletionIssue.vehicleRequired,WorkCompletionIssue.deviceRequired,
      WorkCompletionIssue.notesRequired,WorkCompletionIssue.placementRequired,
      WorkCompletionIssue.configurationRequired,WorkCompletionIssue.checklistRequired]);
    expect(validateCompletion(session), completionIssues(session)
      .map((issue)=>completionIssueLabel(issue,AppLocalizationsId())).toList());
  });
}
