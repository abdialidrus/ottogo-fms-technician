import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// Presentation-only formatting. The caller chooses the timezone or offset
/// before formatting; locale must never be used to infer a timezone.
abstract final class AppFormats {
  static String count(int value, Locale locale) =>
      NumberFormat.decimalPattern(locale.toLanguageTag()).format(value);

  /// Formats the supplied DateTime without converting its time basis.
  /// Call only after locale date symbols have been initialized by the
  /// Flutter localization delegates (or explicitly in isolated tests).
  static String dateTime(DateTime value, Locale locale) =>
      DateFormat.yMMMd(locale.toLanguageTag()).add_jm().format(value);
}
