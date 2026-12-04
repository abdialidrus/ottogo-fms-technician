# FMS Technician design system
## ESA-09.1 — Visual foundation (Checkpoint 040)
Source baseline 662d4c83678e0402707217a205b4ff230200fd11. Authored, NOT TESTED. Engineering Standard v1.0 section 9.1/9.3. Proposed identity: Field Operations Teal, retaining existing FMS seed #176B71 rather than copying HSE identity. Native platform typography, no font assets or additional dependencies. No claim of approved external brand guideline.

- AppTokens: spacing 4/8/12/16/24/32, radius 8/12/16, minimum interactive target 48 dp. AdaptiveContent/AdaptiveCards existing thresholds preserved, gap/inset consume tokens.
- AppTheme: cached Material 3 light and dark ThemeData, ColorScheme.fromSeed, platform text styles with centralized heading weights, outlined inputs, flat rounded cards and button min height. Native state overlays, focus and disabled states retained. No global text scaling override.
- AppSemanticColors ThemeExtension: paired foreground/background for success, warning, danger and info; copyWith/lerp and brightness fallback for standalone hosts. Tone is not business state. Component callers supply icon and localized label in ESA-09.2. Endpoint theme contrast tests authored for 4.5:1; transition colors and actual rendered states not certified.
- RoutedApp accepts darkTheme and ThemeMode.system, preserves stable router ownership. Demo, auth preview and locked/bootstrap shell use both themes. Existing technicianTheme() remains fixture compatibility helper. No navigation, API, auth or data lifecycle changes. Existing charts consume ColorScheme. Whole-screen token migration, hardcoded strings, full accessibility/contrast and native behavior remain ESA-09.2–09.4/local gates.
- Six test cases authored: two brightness contrast/target tests, extension interpolation, system brightness switching, fallback and narrow 320dp/2x locked shell. No tests/analyzer/build/codegen/dependency resolution/CI/live API. Existing fixtures retained; actual native device and screen reader acceptance pending.

Next ESA-09.2 eight reusable presentation components per standard; then native ID/EN localization and consumer migration.
