import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/l10n/locale_resolution.dart';

void main() {
  const id = Locale('id');
  const en = Locale('en');
  const supported = [id, en];

  test('first supported regional language wins over later exact match', () {
    expect(resolveAppLocale(const [Locale('en', 'GB'), id], supported), en);
    expect(resolveAppLocale(const [Locale('id', 'ID'), en], supported), id);
  });

  test('unsupported languages are skipped in preference order', () {
    expect(resolveAppLocale(const [Locale('ja'), Locale('en', 'AU'), id], supported), en);
    expect(resolveAppLocale(const [Locale('fr'), Locale('id', 'ID'), en], supported), id);
  });

  test('empty, null and wholly unsupported preferences fall back to Indonesian', () {
    for (final preferred in <List<Locale>?>[null, [], const [Locale('ja'), Locale('fr')]]) {
      expect(resolveAppLocale(preferred, const [en, id]), id);
    }
  });

  test('fallback respects actual supported set and rejects empty configuration', () {
    expect(resolveAppLocale(const [id], const [en]), en);
    expect(() => resolveAppLocale(null, const []), throwsArgumentError);
  });
}
