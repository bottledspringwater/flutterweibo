# Native crash and hang diagnostics

User requested implementation of the native diagnostics roadmap item. Continue autonomously; do not reset logins or deliberately crash the installed app. No Git repository exists here; edits remain in the shared workspace.

Use local platform APIs rather than a remote crash SDK. Android ApplicationExitInfo (API 30+) supplies confirmed process exits; uncaught JVM exceptions provide a bounded fallback on API 29. iOS MetricKit supplies OS crash/hang evidence. Neither absence of records nor a suspended process proves a crash. No custom POSIX signal handler.

Native foreground main-thread and Dart-heartbeat watchdogs produce **suspected** stalls after at least 5 seconds, never confirmed ANRs. Backgrounding clears pending checks; debugger pauses are excluded where detectable. Preserve prior uncaught handlers. Work/storage is bounded, outside the main thread where possible. Do not transmit telemetry.

Both native implementations expose `weibo/native_diagnostics`: `snapshot` returns `{schema:1, events:[...], capabilities:[...]}`; `heartbeat` accepts no data and returns null. Register before/with the Flutter engine, start native collection at application startup. Heartbeats run every second only while resumed. Native lifecycle is authoritative and resets on foreground transitions. Snapshot failures must never block startup or report export.

Events (all fields optional except id/atMs/kind/source/platform/evidence):
- id: stable opaque hex/hyphen string up to 80 chars; deduplicate snapshots and relaunches.
- atMs: UTC epoch ms, retention 30 days, max 32 incidents, native file <=128 KiB.
- kind: crash, anr, mainThreadStall, dartStall, flutterError, dartError.
- source: androidExit, androidUncaught, watchdog, metricKit, flutter.
- platform: android, ios, dart. evidence: system, uncaught, suspected.
- version: numeric dotted string or unknown; build: numeric string or unknown; osVersion: numeric dotted string or unknown; buildMode: debug, profile, release, unknown.
- versionSource: process, diagnostic, unknown. Historical Android exit version must come from processStateSummary, never current installed version. MetricKit metadata may supply build but not marketing version: leave unknown when unavailable.
- timeBasis: exact or windowEnd; MetricKit payload time window retained as windowStartMs (atMs is its end, not invented occurrence time).
- durationMs: 0..86400000; reason/signal/exceptionCode: bounded integers.
- frames: <=16 safe strings <=220 chars. Android format `java:fully.qualified.Class.method:line` (no exception messages, paths or arbitrary thread names); iOS `image:UUID:offset` (no raw JSON); Dart `dart:package:weibo_session_probe/path.dart:line:column` or `dart:dart:library:line:column`. Other strings discarded.

Native stores validate on restore, atomically rewrite capped events. App support/noBackup storage; iOS excluded from backup. Native event source files own their persistence. Dart validates again and retains a bounded persisted merged archive; report reads fresh native snapshot and cached evidence, retaining availability even if platform calls fail. Existing 24-hour business ring remains unchanged. Flutter/Dart unhandled error hooks record fixed types and safe stack locations without error messages and preserve existing handlers.

Report format 2 includes current version/system plus separately labelled native/runtime incidents. An empty list says no records, not no crashes. Existing report preview and explicit copy remain. UI text concise Chinese/English in ARB.

Alternatives considered: remote SDK (adds service, data transfer and configuration outside scope); unsafe signal interception (could worsen crashes); native OS evidence plus bounded local watchdog chosen as implementation decision.

Verification: fixture tests for retention/schema/redaction/dedup/storage/bridge failure/lifecycle/error hooks/report; native pure tests where possible; Android and iOS compilation. Real OS ANR/MetricKit delivery and release symbolication require later device validation, explicitly recorded. Keep version-specific Android mappings and iOS UUID/offsets for that purpose.

Sources: https://developer.android.com/reference/android/app/ApplicationExitInfo ; https://developer.apple.com/documentation/metrickit .
