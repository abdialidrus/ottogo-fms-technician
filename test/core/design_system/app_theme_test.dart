import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/design_system/theme/app_semantic_colors.dart';
import 'package:ottogo_fms_technician/core/design_system/theme/app_theme.dart';
import 'package:ottogo_fms_technician/core/design_system/tokens/app_tokens.dart';
import 'package:ottogo_fms_technician/presentation/app.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final theme in [AppTheme.light, AppTheme.dark]) {
    test('semantic contrast and native target policy: ${theme.brightness}', () {
      expect(theme.useMaterial3, isTrue);
      expect(theme.materialTapTargetSize, MaterialTapTargetSize.padded);
      final semantic = theme.extension<AppSemanticColors>()!;
      for (final tone in AppTone.values) {
        final pair = semantic.ofTone(tone);
        expect(contrast(pair.foreground, pair.background), greaterThanOrEqualTo(4.5));
      }
      expect(contrast(theme.colorScheme.onPrimary, theme.colorScheme.primary),
        greaterThanOrEqualTo(4.5));
      expect(contrast(theme.colorScheme.onSurface, theme.colorScheme.surface),
        greaterThanOrEqualTo(4.5));
      expect(theme.filledButtonTheme.style!.minimumSize!.resolve({})!.height,
        AppTokens.minTouchTarget);
      expect(theme.outlinedButtonTheme.style!.minimumSize!.resolve({})!.height,
        AppTokens.minTouchTarget);
    });
  }

  test('extension copy and interpolation preserve all semantic roles', () {
    const light = AppSemanticColors.light;
    const dark = AppSemanticColors.dark;
    final changed = light.copyWith(warning: dark.warning);
    expect(changed.success, same(light.success));
    expect(changed.warning, same(dark.warning));
    for (final tone in AppTone.values) {
      expect(light.lerp(dark, 0).ofTone(tone).foreground, light.ofTone(tone).foreground);
      expect(light.lerp(dark, 1).ofTone(tone).background, dark.ofTone(tone).background);
    }
    expect(light.lerp(null, .5), same(light));
  });

  testWidgets('locked shell follows system brightness without unlocking', (tester) async {
    addTearDown(tester.binding.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.binding.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const LockedApp(message: 'Synthetic locked'));
    await tester.pumpAndSettle();
    final element = tester.element(find.text('Synthetic locked'));
    expect(Theme.of(element).brightness, Brightness.light);
    tester.binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('Synthetic locked'))).brightness, Brightness.dark);
    expect(find.text('Synthetic locked'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('semantic extension fallback respects host brightness', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: Builder(builder: (context) {
        expect(AppSemanticColors.of(context), same(AppSemanticColors.dark));
        return const SizedBox.shrink();
      })));
    expect(tester.takeException(), isNull);
  });

  testWidgets('locked shell fits narrow viewport and 2x text in dark theme', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.binding.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.binding.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.binding.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const LockedApp());
    await tester.pumpAndSettle();
    expect(find.text('FMS Technician'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
