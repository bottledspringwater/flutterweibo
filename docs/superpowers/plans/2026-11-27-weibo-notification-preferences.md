# Weibo notification preferences implementation plan

> Execution: superpowers:executing-plans; implement in this session.

Goal: read official preferences and use their display modes, with a read-only Settings summary.
Architecture: typed API/model + per-account persistent controller; shared badge widget; inject controller into existing settings page and shell.
Tech: Flutter/Dart, existing secure storage and transports, generated ARB localization.
Spec: ../specs/2026-11-27-weibo-notification-preferences-design.md

Constraints: GET only; UID verified; no cookie clearing; per-account cache; unknown remains unknown; no unsupported follower numeric counts. Existing local system notification switches remain independent.
Review focus: account changes during reads; malformed and unknown values; cached failures; dot-versus-numeric semantics; readonly UI.

- [x] Task 1: tests for parse mappings, badge modes and GET/account checks; run RED; implement weibo_notification_preferences.dart and preference cache/controller; run GREEN.
- [x] Task 2: tests for account-race/cache failures and UI display; run RED; wire controller to main.dart, settings page and message tab badges; add English/Chinese ARB strings; run GREEN.
- [x] Task 3: allowlist only the settings read route; verify existing transport rejection tests; run flutter analyze and whole flutter test suite; document actual results and live verification limits.

## Verification

- Model/API/controller tests first failed because implementation was absent, then passed. Review regressions reproduced cross-owner in-memory exposure and partial mention numeric totals, then passed after fixes.
- Independent review found partial mention counts could appear numeric. Fixed by preserving completeMentions and passing it to the badge; a dedicated widget test verifies dot fallback.
- Final full test command: work/flutter-migration/flutter/bin/flutter test --reporter compact, Flutter 3.50.0: 669 passed. flutter analyze --no-pub: no issues.
- Default PATH Flutter 3.47.6 initially produced 20 painting invariant failures in profile_cover_slideshow_test.dart, media_viewer_touch_test.dart and media_viewer_playback_touch_test.dart. All pass using the project SDK; unrelated tests were not altered. Dependency resolution returned to test_api 0.7.14 and listen 1.0.1 used by that SDK.
- Ruling: settings follow official station badge presentation. Existing local system notifications and their category/permission switches retain their separate meaning; no private native push options or audience-filtered counts are inferred.
- Live settings GET and agreement with the account's website values remain unverified: Codex in-app browser is logged out. No server preferences, cookies, or login state were changed.
- No Git commits/worktrees: this project directory has no Git metadata.
