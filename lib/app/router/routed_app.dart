import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../l10n/locale_resolution.dart';
import 'app_router.dart';

/// Route owner for one immutable launch composition. Do not switch mode
/// inside an instance; a mode change requires a new composition and teardown.
final class RoutedApp extends StatefulWidget {
  const RoutedApp({
    required this.title,
    required this.theme,
    required this.home,
    this.darkTheme,
    this.localizedTitle,
    this.themeMode = ThemeMode.system,
    this.locale,
    super.key,
  });

  final String title;
  final String Function(AppLocalizations)? localizedTitle;
  final ThemeData theme;
  final ThemeData? darkTheme;
  final ThemeMode themeMode;
  final Locale? locale;
  final Widget home;

  @override
  State<RoutedApp> createState() => _RoutedAppState();
}

final class _RoutedAppState extends State<RoutedApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(home: (_) => widget.home);
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: widget.title,
    onGenerateTitle: widget.localizedTitle == null
        ? null
        : (context) => widget.localizedTitle!(AppLocalizations.of(context)),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: widget.locale,
    localeListResolutionCallback: resolveAppLocale,
    theme: widget.theme,
    darkTheme: widget.darkTheme,
    themeMode: widget.themeMode,
    debugShowCheckedModeBanner: false,
    routerConfig: _router,
  );
}
