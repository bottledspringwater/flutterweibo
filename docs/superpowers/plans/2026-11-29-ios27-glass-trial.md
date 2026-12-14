# iOS 27 glass bottom-bar trial

User approved trying liquid_glass_widgets iOS27 preset. Scope: bottom navigation only. Preserve compact centered width (64 per item, constrained by viewport), equal targets, selection/callbacks including repeated tap top/double-tap refresh, native safe insets and list end reachability, optional subscriptions/topics, labels/theme/accessibility/unread badges. No new safe-area blur, no whole-scaffold/route redesign. No social writes/uninstall/login clearing.

Dependencies pinned liquid_glass_widgets1.22.0 and cupertino_icons. MIT licenses remain in Flutter's registry. Premium/Standard are free renderer tiers; Native comparison column is Apple's actual controls.

Root: pubspec+lock, client_shell wiring, main startup, existing navigation integration tests and full validation/docs.
Worker: new lib/navigation/glass_bottom_navigation.dart and focused test/glass_bottom_navigation_test.dart only. Interface GlassBottomNavigation (Widget) accepts required List<NavigationDestination> destinations (from material_ui; configs only), int selectedIndex, ValueChanged<int> onDestinationSelected. Use package GlassTabBar.bottom and explicit ios27 theme, no extra Scaffold/safe area/margins, bar64h and width64*count clamped. Props icon/selectedIcon/label map to GlassTab with badges intact. Single helper source handles theme bridge; no global per-build wrap side effects. Renderer adaptive/fallback for unsupported/test paths; initialize helper if needed coordinated with root. No invisible duplicate Material navigation solely for tests.

Preserve package ios27 defaults initially; no hand-tuned exaggerated optics. Preserve full semantics, press/drag and reduced-motion behavior. Focused tests must target real interactions rather than matching decoration constants. Test old callback repeated taps (package may select onTapDown), dark/light matching app (notOS), compact/even sizing, badges and narrow/6items, offscreen behavior. Root updates existing NavigationBar finders to actual GlassTabBar and handles duplicate painted labels via semantics/hit targets.

Finish: independent review, focused/full test, analyze, Android/iOS Debug builds, existing simulator install update preserving userdata and visual smoke both languages if feasible. Document trial and source rollback paths. No Git repo; authorized in-place checkout, no commit.

## Completion evidence

- Pinned dependency resolved successfully. Wrapper and shell integration use real GlassTabBar.bottom + explicit ios27 theme; original nav callbacks, local theme, safe insets and extendBody preserved.
- Root review reproduced early held-touch activation and moving-drag cancel failures before correcting the gesture adapter. Exact callback sequence and multi-pointer regressions now pass; independent final source review has no outstanding findings.
- All 965 tests passed. Analyze clean. Both Debug builds succeeded. Exact command timings and build tails are in work/ios27-glass-trial/validation-results.json and *-result.txt.
- Actual iPhone Air/iOS27 light Chinese and Android10 dark English five-tab screenshots saved alongside. Both updated in place and preserve app data. Android's initially stalled streamed install was replaced with non-streaming install after preserving-data emulator restart; no installation security checks disabled.
- License/tier explanation and scoped rollback recorded in docs/ios27-glass-trial-2026-11-29.md. Device energy/performance and full accessibility visual acceptance remain explicitly outside this preset trial's verified claims.
