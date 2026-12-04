# FMS Technician design system
## ESA-09.1 — Visual foundation (Checkpoint 040)
Source baseline 662d4c83678e0402707217a205b4ff230200fd11. Authored, NOT TESTED. Engineering Standard v1.0 section 9.1/9.3. Proposed identity: Field Operations Teal, retaining existing FMS seed #176B71 rather than copying HSE identity. Native platform typography, no font assets or additional dependencies. No claim of approved external brand guideline.

- AppTokens: spacing 4/8/12/16/24/32, radius 8/12/16, minimum interactive target 48 dp. AdaptiveContent/AdaptiveCards existing thresholds preserved, gap/inset consume tokens.
- AppTheme: cached Material 3 light and dark ThemeData, ColorScheme.fromSeed, platform text styles with centralized heading weights, outlined inputs, flat rounded cards and button min height. Native state overlays, focus and disabled states retained. No global text scaling override.
- AppSemanticColors ThemeExtension: paired foreground/background for success, warning, danger and info; copyWith/lerp and brightness fallback for standalone hosts. Tone is not business state. Component callers supply icon and localized label in ESA-09.2. Endpoint theme contrast tests authored for 4.5:1; transition colors and actual rendered states not certified.
- RoutedApp accepts darkTheme and ThemeMode.system, preserves stable router ownership. Demo, auth preview and locked/bootstrap shell use both themes. Existing technicianTheme() remains fixture compatibility helper. No navigation, API, auth or data lifecycle changes. Existing charts consume ColorScheme. Whole-screen token migration, hardcoded strings, full accessibility/contrast and native behavior remain ESA-09.2–09.4/local gates.
- Six test cases authored: two brightness contrast/target tests, extension interpolation, system brightness switching, fallback and narrow 320dp/2x locked shell. No tests/analyzer/build/codegen/dependency resolution/CI/live API. Existing fixtures retained; actual native device and screen reader acceptance pending.

Next ESA-09.2 eight reusable presentation components per standard; then native ID/EN localization and consumer migration.

## ESA-09.2 — Reusable presentation components (Checkpoint 041)
Baseline ba4de7107ee01bd6c79d3ec8bec51211d698eb53. Authored, NOT TESTED. Eight components from standard sections 9.1–9.3 are under lib/core/design_system/components; no additional dependency.
- AppActionButton: required label/loadingLabel and nullable callback; loading removes native callback, replaces visible label, excludes decorative icon/progress semantics. Caller still owns admission and async completion. Native FilledButton, 48dp minimum target.
- AppMessage: caller-provided message, tone, icon and optional live region; semantic color pair. AppStatusBadge: caller label/tone/icon, wrapping label; no business status mapping.
- AppLoadingState: one explicit accessible progress label, inline state. AppEmptyState and AppErrorState: safe text, optional action/retry label + callback provided together; absent pair hides action, no fetch or retry policy. Caller owns scrolling and safe localized strings.
- AppSectionHeader: responsive actual parent width below 400dp or effective title scaling >=1.5 (TextScaler.scale(actualTitleFontSize)/fontSize) stacks action; wide layout constrains trailing to 40% width. Unbounded width stacks; caller supplies responsive trailing widget.
- showAppConfirmationDialog: native scrollable AlertDialog, explicit positive result only; cancel/back/barrier return false, destructive color optional, no mutation. Caller revalidates eligibility before action.
- Decorative icons excluded from semantics; no fixed content heights, no global scaling override. 14 authored widget cases covering callbacks, disabled/loading, 320dp/2x, both themes, semantic labels, optional actions, header thresholds, dialog dismissal and long content. Actual screen reader, nonlinear scaler test, native focus and rendered accessibility remain pending. Test source is not runtime evidence.
- Components are foundations only, not wired across existing screens until ESA-09.4. Indonesian/English caller resources follow ESA-09.3; no hardcoded user-visible copy in components. No operational route, permissions, storage or networking changes.
Next ESA-09.3 native gen-l10n ID/EN scaffolding and locale resolution; no fabricated generated output. No tests/analyzer/build/dependency resolution/codegen/CI/live API.

## ESA-09.3 — Native localization (Checkpoint 042)
See LOCALIZATION.md: ID/EN ARB and generator configuration, ordered locale resolution, localized locked/startup/error shells, presentation formatting helpers. 12 tests authored, NOT TESTED. Generated sources deliberately absent; full feature localization and component consumers next ESA-09.4.

Checkpoint 043 (ESA-09.4A): auth preview and dashboard adopt shared components and paired ID/EN labels. Other screens and confirmation migration remain pending. See LOCALIZATION.md. NOT TESTED.

Checkpoint 044: inventory/activity/scanner/Sync Center consume shared presentation components and ID/EN resources; actual accessibility and runtime acceptance pending. See LOCALIZATION.md.

Checkpoint 046: WorkEditor and fuel workspace/panel use shared headings, messages, action and explicit work completion confirmation; localized chart labels. Source migration authored, runtime acceptance open. See LOCALIZATION.md.
