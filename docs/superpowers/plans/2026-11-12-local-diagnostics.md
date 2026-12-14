# Local Diagnostics Implementation Plan

> Execute in the current workspace. Run each regression before and after the corresponding implementation.

**Goal:** Diagnose startup, login, feed and inbox problems in a previewable, user-copied report.

**Architecture:** Typed diagnostic events feed both the debug console and a bounded, app-private cache. The settings page adds a user-authored description to a snapshot and writes to the clipboard only after confirmation in the preview.

**Scope:** First version selected in the conversation. No backend, raw network capture, crash SDK or credential logging. Keep Android 10 and iOS 15 targets. Use fixed event, source and outcome enums, numeric fields, and allowlisted runtime metadata.

- [x] Add bounded event storage and report serialization in `lib/diagnostics/diagnostic_log.dart`. Exercise persistence, eviction, expiry and rejection of arbitrary fields in `test/diagnostic_log_test.dart`.
- [x] Instrument app startup, cookie readiness, login, feed loads and message sources; capture allowed HTTP status and numeric response codes at the transport boundary. Verify that a successful HTTP response can still result in a parsing failure.
- [x] Add `lib/diagnostics/diagnostic_report_page.dart` and the settings entry. Exercise preview and explicit copying with a test clipboard.
- [x] Run Flutter tests and static analysis; record what has been verified in README and CONTEXT. The workspace is not a Git checkout.

Verification: 164 local Flutter tests, static analysis, Android Debug APK and iOS simulator build passed. Report preview and explicit clipboard copy were verified by a widget test.
