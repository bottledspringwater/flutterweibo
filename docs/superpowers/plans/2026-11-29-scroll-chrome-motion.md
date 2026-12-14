# Scroll chrome motion implementation plan

> Execute inline with superpowers:executing-plans; user requests autonomous fixes.

Goal/spec: Smooth the title and navigation animation during scrolling, replacing instantaneous removal. Existing option and home-only scope remain. Preserve system safe areas, list content extending behind bottom bar, target state and repeated-tap navigation. No bottom safe-area blur.
Architecture: New ScrollChromeScaffold owns a reversible 220ms hide / 280ms reveal animation. Stable body child and mounted AppBar/navigation; toolbar height collapses smoothly while bottom bar translates/fades outside viewport. Root scroll updates accumulate 32 logical pixels to hide / 16 to reveal, ignore ballistic bounce, nested/horizontal scroll, and reveal at the top. Disable animations snaps; scope changes reset chrome shown.
Files: lib/navigation/scroll_chrome_scaffold.dart (presentation), lib/navigation/client_shell.dart (scroll intent/integration), test/client_shell_test.dart (real gestures/layout/state).

- [x] RED: Update existing hide test to assert offscreen/hit behavior and mounted state; add mid-transition geometry, small reversal, ballistic bounce/top reset and reduced-motion cases.
- [x] GREEN: Implement the scaffold wrapper with stable bottom padding, AppBar's natural-size toolbar content sliding upwards inside its animated extent, safe top inset and retained state; use one animation for both bars and stop hidden child tickers/semantics/touch. Ignore reduced-motion animations and reset on page/feed scope changes.
- [x] GREEN: Replace direction-only listener with ScrollUpdateNotification drag distance and thresholds; preserve preference disabled behavior and existing route/axis/depth guards.
- [x] Verify shell/navigation/theme/status-bar/layout regressions; fresh final source review; analyze and dual Debug builds. Render feasible motion samples without social writes, clearing sessions, or calling customer-service history.
- [x] Record evidence, limits and roadmap update. Authorized in-place non-Git workspace; retain artifacts, no commits.

Final evidence: work/scroll-chrome-motion/progress.md, validation-results.json, *-result.txt, frames/ and preview.gif. Mouse-wheel regression and title-position assertions were verified RED→GREEN; the complete related set is 78 passing tests.
