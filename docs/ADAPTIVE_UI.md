# Adaptive UI — mandatory product requirement (2026-12-04)

Target: Android/iOS phones and Android tablets/iPads, portrait only as product design target, same feature set, offline behavior and business state. No landscape-specific product design. Use available logical width/height, not hardware model, physical pixels or device-type packages. Do not shrink the entire UI or lock text scaling.

| Width | Class | Layout |
| --- | --- | --- |
| <600 dp | compact | one-column, bottom navigation |
| 600–839 dp | medium | responsive cards; rail when width >=720 and height >=640 and text scale <=1.5 |
| >=840 dp | expanded | same adaptive navigation; constrained wide content |

Form max width 720, content max 1120, camera max 900, auth existing max 520. Card columns based on actual inner width >=600 and scale <=1.5, natural height; short/large-text windows fall back to bottom navigation. All limits are provisional design decisions. Keep fields scrollable with keyboard, 48dp target for primary controls, meaningful semantics, no color-only status, long identifiers wrap, support platform text scaling to 2x. Avoid unbounded nested scroll views. Preserve state across viewport changes. Use shared components; no duplicated phone/tablet workflows. Future tablet list-detail and two-pane calibration are optional enhancements, not implemented.

Orientation: upright portrait preference via SystemChrome and generated Android manifest/iPhone+iPad Info.plist. UIRequiresFullScreen=true used for legacy iPad fullscreen compatibility, not a guarantee on current/future iPadOS. Android 16 target API 36+ with display width >=600dp may ignore the lock; iPadOS 26+ deprecates fullscreen compatibility, newer window modes may override. Do not downgrade target SDK or force rotate/letterbox with transformed widgets. Maintain usable fallback when OS overrides portrait. Native template and target device verification required; strict lock across all supported hardware/OS is a release risk, not a completed capability.
References: https://api.flutter.dev/flutter/services/SystemChrome/setPreferredOrientations.html ; https://developer.apple.com/documentation/technotes/tn3192-migrating-your-app-from-the-deprecated-uirequiresfullscreen-key .

Acceptance matrix (manual + widget tests, not executed): 320x640, 360x800, 390x844, 600x960, 768x1024, 820x1180, 1024x1366 logical pixels; text scales 1.0,1.3,2.0; keyboard/insets, long text, empty/loading/error, switching tabs, draft recovery on resize, rotation fallback. On physical phones/tablets test camera/torch/manual entry, permissions, dialogs, scrolling/IME, scan aspect ratio, safe areas, data persistence and same feature availability. Verify no RenderFlex overflow/clipping, controls reachable, no unintended state resets. Test native Android 16+ large screens and modern iPadOS specifically. No native project generated or CI/build/test executed.

Authored test source: test/adaptive_layout_test.dart covers the 21 portrait viewport/scale shell combinations, layout rules, tab/search resize preservation and constrained width. The test is not full-page or native orientation coverage. Physical device, IME, scanner, workflow and all remaining screen checks are deferred.
