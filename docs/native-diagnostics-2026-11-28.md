# Native diagnostics implementation checkpoint

Status: implementation, independent review, final tests and both Debug builds complete. Simulator app launched and retained login; actual report preview remains unverified because CUA scrolling/dragging repeatedly returned noWindowsAvailable. Spec and plan are in docs/superpowers/{specs,plans}/2026-11-28-native-diagnostics*.md.

User asked to continue to completion, including after quota exhaustion. Codex cannot self-restart when quota is exhausted; resume using this checkpoint. Do not recursively launch codex exec resume. Do not redo completed prior chat/composer/sharing work.

Android and iOS native collectors are independent; Dart bridge, durable archive, report and startup hooks handled in root session. Contract in spec is authoritative. SDK: /Users/yu/Documents/Codex/2026-10-01/codex-2/work/flutter-migration/flutter/bin/flutter.

Completed: bounded validated Dart archive (32/30days/128KiB), lifecycle heartbeat, Flutter/Dart hooks preserving handlers, report format2 preview/native evidence with source capabilities, original version preserved. Existing business ring unchanged. `main.dart` starts hooks early and opens durable archive asynchronously. Root merged archive path applicationSupport/native-diagnostics/merged.json; iOS native directory excluded from backup, Android allowBackup=false.

## Implemented

- Android Application startup installs a chained uncaught JVM handler and OS exit collection. API30+ reads confirmed Java/native crash or ANR reasons; original version/build/OS comes from the dying process state summary, otherwise unknown. Optional ANR traces are bounded32KiB and reduced to16 Java code locations. Force-stop, low-memory and ordinary exits are not crashes. API29 retains JVM and suspected stall evidence only.
- iOS starts MetricKit subscription and cached payload import before Flutter. Crash/hang events retain per-diagnostic application version/build and report time window; frames contain only binary UUIDs/offsets. No custom signal handlers and no claim that every fatal event is captured.
- Native foreground watchdogs and one-second Dart heartbeats record suspected stalls after5seconds. Native lifecycle/debugger/scheduling-gap guards reset evidence; native timers stop on background lifecycle. These are local diagnostic probes, not content refresh.
- Automatic fields omit exception descriptions, Cookie/UID, URLs, local paths and chat text. Native and merged archives each cap32records/30days/128KiB (two bounded files; temporary atomic-write files may briefly coexist). Existing foreground/background business rings keep their current budgets; the foreground ring stays200records/24hours.
- Report format2 includes current environment, existing business events, separately labelled native/runtime incidents and fixed collection capabilities. Each incident keeps its original version. Existing preview and explicit copy remain; entering the report never logs out.

## Review and regression evidence

Initial missingimplementation RED: /private/tmp/weibo-native-red.log; report RED: /private/tmp/weibo-native-report-red.log. Final focused diagnostics:12passed (/private/tmp/weibo-native-focused-final.log).

Three Important findings were reproduced and fixed:
1. Error storm queued201writes for200errors; now one active write plus a dirty flag, <=2writes for the fixture burst, latest snapshot retained.
2. Slow disk blocked collect/report despite valid memory data; persistence now asynchronous after import. The never-completing-writer fixture verifies collection returns.
3. iOS measured stall age from the prior acknowledgement and could report early; it now times the pending probe itself. Native fixture verified RED with two failures, then GREEN.

Android adapter additionally resets OS-background samples without canceling a replacement foreground timer. Independent review found no remaining Important/Critical issues. No deferred minor findings.

Android harness:13/13 via `bash android/tools/test_native_diagnostics.sh`; iOS Foundation harness passes via `swiftc -module-cache-path /private/tmp/weibo-native-swift-cache ios/Runner/NativeDiagnosticsCore.swift ios/NativeDiagnosticsTests/main.swift -o /private/tmp/weibo-ios-native-tests` then running the binary. Both avoid installed user data.

Final analyze passes4.3s (/private/tmp/weibo-native-analyze-final.log). Full suite854passed51s (/private/tmp/weibo-native-full-final.log). Android final Debug APK passes (Gradle15.6s, /private/tmp/weibo-native-android-final.log). Final iOS simulator Debug passes (Xcode26.1s, /private/tmp/weibo-native-ios-final.log). Existing plugin built-in-Kotlin/Swift-Package-Manager migration warnings remain; dependencies were not upgraded.

iOS updated app started with the compiled binary, restored the existing account and displayed the timeline and settings. CUA scroll/drag repeatedly failed with noWindowsAvailable before the report row could be reached, so actual simulator report preview/native capability response is not claimed verified. Automated preview verifies format2 and redaction; platform collector sources compiled. No clipboard copy or external transmission was performed. The brief launch white screen resolved during normal startup.

## Using and validating

After reopening a crashed/hung app: 我的 → 设置 → 报告问题 → 预览报告 → 复制脱敏报告. Review the text first; manually entered descriptions are user-provided and may contain personal information.

OS delivery is not guaranteed; an empty archive does not prove no crash. Actual OS ANR/MetricKit delivery, OEM trace variations, low-memory crash durability, device battery measurements, on-device lifecycle/debugger behavior and iOS backup-exclusion flag readback remain unverified. Preserve the exact release dSYM/native symbols and Android mapping files when distributing builds; UUID/offset evidence alone is not a symbolicated stack. Increment version/build for releases. Native profile/release buildMode stays unknown where the platform cannot distinguish them reliably.

Sources: [Android ApplicationExitInfo](https://developer.android.com/reference/android/app/ApplicationExitInfo), [Apple MetricKit](https://developer.apple.com/documentation/metrickit).

Remaining validation: actual report preview/platform capabilities on both devices, OS delivery and device cases above. No production test crashes performed. Do not assume OS delivery from fixture/build results. Code implementation is complete; no further autonomous work is required to satisfy this selected roadmap item.
