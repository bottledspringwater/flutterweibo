# Own Post Pin Implementation Plan

> **Execution:** Root implements and reviews API, transport, detail UI and cache integration. A delegated read-only contract review was unavailable due to quota; do not count it as completed independent review. Use existing TDD and verification workflow.

**Goal:** Implement own-post pin/unpin with verified server state and coherent cached cards.
**Architecture:** Official desktop mutations wrapped in existing session/write guards, profile pin-set readback, timestamped owner-scoped shared metadata patches.
**Tech Stack:** Existing Flutter/Dart, Weibo mobile/desktop sessions, ReadingStore/SQLite; no new dependency.
**Spec:** ../specs/2026-11-28-own-post-pin-design.md

## Constraints / review focus
- Other authors, nonpublic new pins, unknown/failed profile response never write.
- Both native session generations and desktop identity checked; delayed dispatch guard still enforced.
- Acknowledgement alone never flips local pin state; uncertain write is not retried automatically.
- Replacement/multiple pin IDs and unknown old cache metadata cannot leave stale badges or rewrite other post bodies.
- Keep all other detail operations and cache/account isolation working.

## Tasks
- [x] Primary-source contract/live read-only UI audit; save evidence and verification limits.
- [x] Shared pin model/cache/card patches: regression tests then implementation and focused verification.
- [x] Guarded API/no-op/readback/denial/uncertainty/multi-pin fixtures; fixed diagnostic event.
- [x] Detail menu/localized labels and busy/error/session guards; UI regressions.
- [x] Review critical boundaries, full suite/analyze, Android/iOS builds; update roadmap/implementation record and completion audit. 911 tests, clean analysis, both Debug builds; actual social writes remain explicitly unperformed.

SDK /Users/yu/Documents/Codex/2026-10-01/codex-2/work/flutter-migration/flutter/bin/flutter. No Git repository. No real social writes in automated tests.
