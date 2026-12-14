# Native Diagnostics Implementation Plan

> **For agentic workers:** Use executing-plans for Dart integration and dispatching-parallel-agents for independent Android/iOS collectors.

**Goal:** Add bounded local native crash/hang evidence to the existing diagnostic report.
**Architecture:** Independent native collectors expose a shared MethodChannel; Dart validates, persists and exports them alongside existing business events.
**Tech Stack:** Flutter/Dart, Android API 29+, Kotlin, iOS 15+, Swift/MetricKit.
**Spec:** ../specs/2026-11-28-native-diagnostics-design.md

## Constraints and review focus
- Preserve login/data, no remote telemetry, no deliberate crashes of installed app.
- A stale/historical record must retain its original version or unknown, not borrow current version.
- Background suspension/debugger pause is not a confirmed ANR.
- Raw exception text, payloads, cookies, URLs and local paths never enter automatic reports.
- Invalid caches/unsupported platform/failed bridge never prevent startup or report preview.
- Repeated exports/restarts must not duplicate incidents; cap 32/30 days/128 KiB.

## Tasks
- [x] Android: add NativeDiagnostics.kt, lifecycle registration in MainActivity and uncaught startup registration. Exercise pure schema/retention/watchdog decision tests, preserve chained handler, compile APK.
- [x] iOS: add NativeDiagnostics.swift and PBX source reference, register early in AppDelegate. Exercise safe MetricKit mapping/lifecycle/storage using fixtures without crashing app, compile simulator app.
- [x] Dart: failing tests in native_diagnostics_test.dart for safe schema, stable dedup, eviction, disk recovery, bridge timeout/failure, lifecycle and hooks. Implement lib/diagnostics/native_diagnostics.dart and startup/error integration in main.dart; run focused tests.
- [x] Report: fixture test proves native events appear in preview without raw payload, unsupported collection stays usable; implement section + ARB and format 2.
- [x] Review all boundaries and resolve important findings; run full Flutter tests/analyze, Android/iOS builds, update roadmap and durable progress note.

No commits/worktree creation: project is not a Git repository. Tests/native fixture runs must not touch user data.
