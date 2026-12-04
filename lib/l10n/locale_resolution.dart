import 'package:flutter/widgets.dart';

/// Select the first supported language in the ordered device preferences.
/// Regional variants of ID/EN select the language-only supported locale.
/// No locale persistence or inference from timezone, IP or account.
Locale resolveAppLocale(
  List<Locale>? preferredLocales,
  Iterable<Locale> supportedLocales,
) {
  final supported = supportedLocales.toList(growable: false);
  if (supported.isEmpty) {
    throw ArgumentError('At least one supported locale is required.');
  }
  for (final preference in preferredLocales ?? const <Locale>[]) {
    for (final locale in supported) {
      if (locale == preference) return locale;
    }
    for (final locale in supported) {
      if (locale.languageCode == preference.languageCode) return locale;
    }
  }
  for (final locale in supported) {
    if (locale.languageCode == 'id') return locale;
  }
  return supported.first;
}
