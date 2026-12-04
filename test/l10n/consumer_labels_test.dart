import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/features/authentication/presentation/auth_failure_message.dart';
import 'package:ottogo_fms_technician/features/authentication/presentation/bloc/auth_state.dart';
import 'package:ottogo_fms_technician/features/work_sessions/presentation/work_failure_message.dart';
import 'package:ottogo_fms_technician/features/work_sessions/presentation/work_kind_presentation.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations_en.dart';
import 'package:ottogo_fms_technician/l10n/generated/app_localizations_id.dart';

void main() {
  final id = AppLocalizationsId();
  final en = AppLocalizationsEn();

  test('typed failures preserve login, session and logout meaning in both languages', () {
    for (final strings in [id, en]) {
      expect(authFailureMessage(const AuthenticationFailure(), AuthAction.login, strings: strings), strings.authFailureLogin);
      expect(authFailureMessage(const AuthenticationFailure(), AuthAction.refresh, strings: strings), strings.authFailureSession);
      expect(authFailureMessage(const StorageFailure(), AuthAction.logout, strings: strings), strings.authFailureLogout);
      expect(authFailureMessage(const SecurityFailure(), AuthAction.login, strings: strings), strings.authFailureSecurity);
      expect(authFailureMessage(const InactiveAccountFailure(), AuthAction.login, strings: strings), strings.authFailureInactive);
    }
  });

  test('work errors preserve committed-but-refresh-failed distinction', () {
    for (final strings in [id, en]) {
      expect(workFailureMessage(const ConflictFailure(), strings: strings), strings.workFailureConflict);
      expect(workFailureMessage(const ConflictFailure(), afterCommit: true, strings: strings), strings.workFailureCommitted);
    }
  });

  test('kind labels localized; legacy caller fallback remains Indonesian', () {
    expect(kindLabel(WorkKind.installation, strings: en), 'GPS installation');
    expect(kindLabel(WorkKind.calibration, strings: en), 'Fuel calibration');
    expect(kindLabel(WorkKind.installation), id.kindInstallation);
  });

  test('cooldown message plural does not change the admission count', () {
    expect(en.authWait(1), 'Wait 1 second');
    expect(en.authWait(45), 'Wait 45 seconds');
    expect(id.authWait(45), 'Tunggu 45 detik');
  });
}
