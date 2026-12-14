# Background Check Reporting Implementation Plan

> **For agentic workers:** Root executes data/worker changes; an independent agent implements UI/report after reading shared model contract. Use executing-plans and dispatching-parallel-agents.

**Goal:** Show durable, accurate background notification check evidence in settings and reports.
**Architecture:** Bounded epoch-scoped SQLite history, typed sync outcomes/progress, testable worker runner; localized latest status and report section.
**Tech Stack:** Existing Dart/Flutter, sqflite, Workmanager; no new dependencies/native scheduling change.
**Spec:** ../specs/2026-11-28-background-check-reporting-design.md

## Constraints and review focus
- Started, read, committed and OS-submitted are separate evidence; empty/lease-skipped is never checked-success.
- Existing sessions/config/counters/outbox survive schema3→4.
- No UID/epoch/credentials/content/raw exceptions in exports; current epoch filters account/config changes.
- Late callbacks after timeout/stop cannot finish success or overwrite final records.
- History errors/slowness cannot break refresh/report; foreground doesn't generate a fake background check.

## Tasks
- [x] Model/store: RED→GREEN strict schema, real migration/reopen, current epoch,32/7day cap, immutable results and conditional progress/final writes.
- [x] Sync/runner: RED→GREEN actual read/commit evidence, skips, permission/delivery failures, cancellation/timeout/late result; connect real callback.
- [x] UI/report: latest check ListTile, localized short reasons, last10 report records, unavailable/empty fallback, injectable loader tests.
- [x] Independent review, full suite/analyze/builds; update roadmap/checkpoint with actual verification and OS validation limits.

No Git repository: work in place, preserve unrelated work; no commits or worktrees. SDK: /Users/yu/Documents/Codex/2026-10-01/codex-2/work/flutter-migration/flutter/bin/flutter.
