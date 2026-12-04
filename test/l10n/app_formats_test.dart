import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ottogo_fms_technician/l10n/app_formats.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id');
    await initializeDateFormatting('en');
  });

  test('count separators follow locale without changing numeric value', () {
    expect(AppFormats.count(12345, const Locale('id')), '12.345');
    expect(AppFormats.count(12345, const Locale('en')), '12,345');
  });

  test('date formatting keeps supplied wall-clock time, not locale-derived timezone', () {
    final observed = DateTime.utc(2026, 12, 4, 15, 30);
    final id = AppFormats.dateTime(observed, const Locale('id'));
    final en = AppFormats.dateTime(observed, const Locale('en'));
    expect(id, contains('15.30'));
    expect(en, contains('3:30'));
    expect(id, isNot(en));
    expect(observed.isUtc, isTrue);
    expect(observed.hour, 15);
  });
}
