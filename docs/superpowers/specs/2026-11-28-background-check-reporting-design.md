# Background notification check reporting

User asked to include successful background checks in diagnostic reports and asked for a better way to report them. Implement a compact latest-check status in notification settings plus recent durable check history in existing report preview. Keep local only; no alert after each check, telemetry upload, or foreground test button that pretends to prove OS scheduling. Existing content feeds remain excluded from background refresh.

Reuse NotificationStore SQLite, schema4 migration (existing config/counters/outbox intact), separate background_checks table. Runs scoped internally to current notification epoch; never export UID/fingerprint/epoch/cookies/URLs/counts by category. Prune global history to32 runs/7days. Capture task start before network, save safe progress after actual read/commit/system-notification submission, finish once. Timeout/stopped work cannot overwrite final state or finish as success later. An unfinished old run means incomplete, not an inferred OS crash. Collection failure must not break notification checking or report export.

Model in lib/messages/notifications/background_check_record.dart:
- BackgroundCheckState: running, checked, skipped, failed, timedOut, cancelled.
- BackgroundCheckReason: none, disabled, signedOut, noCategories, wifiRequired, busy, foreground, sessionChanged, sessionExpired, noData, network, unavailable, permissionOff, deliveryFailed.
- BackgroundCheckRecord: id, startedAtMs, finishedAtMs?, state, reason, readSucceeded, persisted, notificationsSubmitted, notificationFailures, version, build; immutable and strict fromJson/toReportJson boundary. Version numeric dotted/build numeric or unknown. No raw error descriptions. Counts bounded0..6. `toReportJson()` exports UTC times and fixed fields only.
- BackgroundCheckHistory: available bool, records List<BackgroundCheckRecord>.
- NotificationStore.backgroundChecks(): Future<List<BackgroundCheckRecord>>, current epoch only, newest first. Start/progress/finish methods root-owned; run handle retains epoch only internally.
- loadBackgroundCheckHistory(): Future<BackgroundCheckHistory> in background_check_history.dart opens/closes a separate NotificationStore connection, catches failure; report times out after2s and distinguishes unavailable/no records.

Settings uses settings.store.backgroundChecks() alongside refresh/resume, shows one ListTile with latest local time and terse status. Inactive unfinished record older30seconds says incomplete; not 'currently checking' forever. Optional tap shows existing DiagnosticReportPage with no duplicated test/search/settings entry. If data unavailable show unavailable, never fabricate never-ran or success. Query filtered current epoch when settings change, so old account/config cannot masquerade as a current result.

Report optional injectable `Future<BackgroundCheckHistory> Function()? loadBackgroundChecks`, default helper. Add section of last10 records (no need to change reportformat2 additive schema). Distinguish read/persist/submitted stages in machine-readable fixed JSON; explain no records vs unavailable concisely. Existing preview before explicit copy stays.

NotificationSync.run returns typed summary with reason/read/persist/submitted/failure values and exposes safe optional progress callback. Existing callers ignoring result keep behavior. NotificationStore.observe returns bool only after at least one selected counter actually committed; missing/unknown counters are not success. Preserve foreground suppression, baseline quietness, outbox retries, lease, identity guards and retired notifications.

Extract background orchestration to testable NotificationBackgroundRunner, used by real Workmanager callback; deadline includes preflight (20seconds), cancellation closes reader. Record started/finished, failure/skip reason, real progress. Only actual load completion marks readSucceeded, only committed observe marks persisted, only successful show that remains active counts submitted. OS accepted is not proof a banner was visible. No changing OS schedules/permissions for tests.

Verification: real SQLite migration/restart/epoch isolation/pruning, runner network/skip/lease/timeout/cancel/permission/delivery cases, late completion cannot corrupt finished record, localized compact settings/report and unavailable/slow history fallback. Full Flutter suite/analyze and both builds as appropriate. Real OS natural scheduling remains separate validation.
