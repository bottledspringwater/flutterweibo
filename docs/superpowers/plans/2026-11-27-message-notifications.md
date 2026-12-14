# Message notifications implementation plan

> **For agentic workers:** Use superpowers:executing-plans inline, TDD for behavior and one final fresh review.

**Goal:** Deliver user-controlled, account-safe local notifications for message unread increases, with system background polling and tap routing.
**Architecture:** SQLite ledger + lightweight shared counter service; plugin boundaries for local notification delivery and Workmanager; frozen secure cookie session for headless read-only transport. Existing foreground unread reads feed the ledger.
**Tech Stack:** Flutter/material_ui, sqflite, flutter_local_notifications, workmanager, existing secure storage/HTTP.
**Spec:** docs/superpowers/specs/2026-11-27-message-notifications-design.md

## Global constraints
No timeline/subscription/library/profile/supertopic background refresh, no server read markers, no social writes or cookie clearing. Master notifications default off; permission requested only by enabling. Short zh/en ARB strings. Android 10/iOS 15 floors. No bottom safe-zone blur. No Git repository; execute in place and retain ledger.

## Review focus
Account switches and disable while awaiting a request or posting; background cookie storage locked/unavailable; simultaneous foreground/background runs; missing/decreasing/replaced counters; permission revoked/show failure/cold-start taps. Do not treat a build as physical notification/background acceptance.

### Task 1: Persistent notification model and settings
Files: messages/notifications/{notification_store,notification_sync,notification_settings_page}.dart; unread_counts.dart; ARBs; tests notification_sync_test.dart/notification_settings_test.dart.
Interfaces: NotificationStore owns transactional identity/preferences/counters/lease/outbox; NotificationSync observes a typed counter map and calls an injected NotificationDelivery; settings explicitly requests platform permission.
- [x] RED tests for quiet baseline, increases/decreases/missing fields, no duplicate across reopen/concurrency, settings persistence, disabled/owner epoch stale jobs, permission rejection and failed delivery retry.
- [x] Implement ledger, sync and localized settings UI; install compatible plugin dependencies.
- [x] Run targeted and full tests/analyze; record evidence.

### Task 2: Native delivery, background worker and app integration
Files: notifications/{notification_platform,notification_background,notification_runtime}.dart; main.dart/client_shell.dart/cookie_backup.dart/diagnostic_log.dart; Android Gradle/manifest/icon; iOS AppDelegate/Info.plist; plugin tests.
Interfaces: runtime.initialize/bindVerifiedOwner/suspend/setEnabled/checkForeground/takeTap; platform initializes silently and routes bounded payloads; worker reads only unread endpoint using backup credentials and persisted verified owner. Main defers tap routing until verified restore.
- [x] RED tests for frozen credentials/no writes, sole allowed unread endpoint, identity mismatch/storage unavailable, tap parsing/deferral/wrong account, disable/logout, native permission/show channel boundaries and background scheduling settings.
- [x] Implement headless worker and native setup, foreground observation, settings entry and category/inbox routes. Add safe diagnostic tags.
- [x] Run focused regressions, full suite and analysis.

### Task 3: Review and final acceptance
- [x] One fresh independent final review; fix Important findings with RED/GREEN, record other decisions.
- [x] Sequential Android Debug and iOS simulator builds, preserving installed user data.
- [x] Update context/roadmap/ledger with exact evidence, counter limitations and device acceptance still needed.
