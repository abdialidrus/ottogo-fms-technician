import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import 'cubit/preview_preferences_cubit.dart';

final class PreviewSettingsPage extends StatelessWidget {
  const PreviewSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final cubit = context.watch<PreviewPreferencesCubit>();
    final preferences = cubit.state;
    String themeLabel(ThemeMode value) => switch (value) {
      ThemeMode.system => strings.settingsFollowDevice,
      ThemeMode.light => strings.settingsLight,
      ThemeMode.dark => strings.settingsDark,
    };
    String languageLabel(PreviewLanguage value) => switch (value) {
      PreviewLanguage.system => strings.settingsFollowDevice,
      PreviewLanguage.indonesian => 'Bahasa Indonesia',
      PreviewLanguage.english => 'English',
    };

    return Scaffold(
      appBar: AppBar(title: Text(strings.demoPageTitle(strings.settingsTitle))),
      body: SafeArea(
        child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            AppSectionHeader(title: strings.settingsAppearance),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(strings.settingsTheme),
                const SizedBox(height: 8),
                for (final mode in ThemeMode.values)
                  _Option(label: themeLabel(mode), selected: mode == preferences.theme,
                    onSelect: () => cubit.setTheme(mode)),
              ],
            ))),
            const SizedBox(height: 16),
            AppSectionHeader(title: strings.settingsLanguage),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final language in PreviewLanguage.values)
                  _Option(label: languageLabel(language), selected: language == preferences.language,
                    onSelect: () => cubit.setLanguage(language)),
              ],
            ))),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: cubit.restoreDefaults,
              icon: const Icon(Icons.restart_alt), label: Text(strings.settingsReset)),
            const SizedBox(height: 20),
            AppSectionHeader(title: strings.settingsAbout),
            AppMessage(message: strings.settingsPreviewNotice, tone: AppTone.info,
              icon: Icons.science_outlined),
            const SizedBox(height: 8),
            Text(strings.settingsTemporary),
            Text(strings.settingsNoConnection),
          ]),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.label, required this.selected, required this.onSelect});
  final String label;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: ListTile(
      leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
      title: Text(label),
      onTap: onSelect,
    ),
  );
}
