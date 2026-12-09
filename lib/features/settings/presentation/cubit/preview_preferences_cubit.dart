import 'package:bloc/bloc.dart';
import 'package:flutter/material.dart';

enum PreviewLanguage { system, indonesian, english }

/// Display preferences only, independent of account and workspace scope.
final class PreviewPreferences {
  const PreviewPreferences({
    this.theme = ThemeMode.system,
    this.language = PreviewLanguage.system,
  });

  final ThemeMode theme;
  final PreviewLanguage language;

  Locale? get locale => switch (language) {
    PreviewLanguage.system => null,
    PreviewLanguage.indonesian => const Locale('id'),
    PreviewLanguage.english => const Locale('en'),
  };
}

/// One demo composition owns these preferences; no persistence or I/O.
final class PreviewPreferencesCubit extends Cubit<PreviewPreferences> {
  PreviewPreferencesCubit() : super(const PreviewPreferences());

  void setTheme(ThemeMode value) {
    if (isClosed || state.theme == value) return;
    emit(PreviewPreferences(theme: value, language: state.language));
  }

  void setLanguage(PreviewLanguage value) {
    if (isClosed || state.language == value) return;
    emit(PreviewPreferences(theme: state.theme, language: value));
  }

  void restoreDefaults() {
    if (isClosed) return;
    emit(const PreviewPreferences());
  }
}
