import 'package:flutter/material.dart';

/// Presentation tones, not permission or business status.
enum AppTone { success, warning, danger, info }

@immutable
final class ToneColors {
  const ToneColors({required this.foreground, required this.background});
  final Color foreground;
  final Color background;

  ToneColors lerp(ToneColors other, double t) => ToneColors(
    foreground: Color.lerp(foreground, other.foreground, t)!,
    background: Color.lerp(background, other.background, t)!,
  );
}

@immutable
final class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.success, required this.warning,
    required this.danger, required this.info,
  });

  static const light = AppSemanticColors(
    success: ToneColors(foreground: Color(0xFF14532D), background: Color(0xFFDCFCE7)),
    warning: ToneColors(foreground: Color(0xFF713F12), background: Color(0xFFFEF3C7)),
    danger: ToneColors(foreground: Color(0xFF991B1B), background: Color(0xFFFEE2E2)),
    info: ToneColors(foreground: Color(0xFF164E63), background: Color(0xFFCFFAFE)),
  );

  static const dark = AppSemanticColors(
    success: ToneColors(foreground: Color(0xFFBBF7D0), background: Color(0xFF143D28)),
    warning: ToneColors(foreground: Color(0xFFFDE68A), background: Color(0xFF422B12)),
    danger: ToneColors(foreground: Color(0xFFFECACA), background: Color(0xFF481C20)),
    info: ToneColors(foreground: Color(0xFFBAE6FD), background: Color(0xFF123443)),
  );

  final ToneColors success;
  final ToneColors warning;
  final ToneColors danger;
  final ToneColors info;

  ToneColors ofTone(AppTone tone) => switch (tone) {
    AppTone.success => success,
    AppTone.warning => warning,
    AppTone.danger => danger,
    AppTone.info => info,
  };

  /// Safe fallback for standalone widgets embedded in a plain MaterialApp.
  static AppSemanticColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  AppSemanticColors copyWith({
    ToneColors? success, ToneColors? warning,
    ToneColors? danger, ToneColors? info,
  }) => AppSemanticColors(
    success: success ?? this.success, warning: warning ?? this.warning,
    danger: danger ?? this.danger, info: info ?? this.info,
  );

  @override
  AppSemanticColors lerp(covariant AppSemanticColors? other, double t) {
    if (other == null) return this;
    return AppSemanticColors(
      success: success.lerp(other.success, t), warning: warning.lerp(other.warning, t),
      danger: danger.lerp(other.danger, t), info: info.lerp(other.info, t),
    );
  }
}
