# Favorite Tags Implementation Plan

> Execute inline with executing-plans/TDD; user explicitly requests autonomous implementation. Existing project has no Git repository; edit in place and keep this record. Final fresh review attempted where available, never fabricate approval.

**Goal:** Read and browse account-scoped favorite tags with independent automatic pagination.
**Architecture:** Existing desktop transport and identity checks; typed paged tags, reusable tag state/picker, one FeedController/scroll per selected scope.
**Tech Stack:** Existing Flutter3.50.0/Dart/Material UI, no new dependencies.
**Spec:** ../specs/2026-11-28-favorite-tags-design.md

## Review focus

- Wrong account or session changes between private read steps must discard results.
- Cursor reuse across account, tag or likes must fail before reading a mismatched list.
- Empty, malformed, repeated and deleted-item pages must not loop or silently mix ranges.
- Slow replies after switching, refreshing, account changes or disposal must not revive old state.
- Many/long labels, small screens and English must keep content and selection accessible.

## Tasks

- [x] Read official bundle/capture and audit current official navigation in Codex browser. No custom tags currently; no production writes.
- [x] API and transport: add `fetchTags(uid,cursor)` returning FavoriteTagPage; `fetch(...,{String tagId='0'})`; optional generation checks. Test literal requests, special IDs, paged/count shapes, cursor ownership and invalid data; watch RED then GREEN.
- [x] Directory controller and picker: independent paged state; refresh/duplicate/error/account/dispose guards; shared automatic pagination and localized system labels. Test state and short-list/scroll/retry behavior.
- [x] Page: compact dropdown within Favorites tab; scope controllers+scrolls, likes separate, dynamic tags and account reset, late responses. Pass generation from main. Widget tests before implementation, then focused regression.
- [x] Review boundaries; full suite/analyze, Android/iOS Debug builds; update roadmap and verification record with actual results and limits.

SDK: `/Users/yu/Documents/Codex/2026-10-01/codex-2/work/flutter-migration/flutter/bin/flutter`. Preserve login and existing installed-app data; no native version upgrades.

## Execution record

- API and missing UI/controller tests first failed on missing feature; new regressions reproduced deleted-only truncation, partial malformed rows, stale rename label, API replacement and keyboard activation. The test helper declaration ordering was corrected before trusting RED results.
- A fresh read-only reviewer identified those five concrete boundaries. All enter the fix pass: API bridges deleted-only pages, rejects each malformed row; directory syncs label; TabBar's full and keyboard-accessible tap drives picker; main retains a stable API while an explicit replacement resets page state.
- Focused verification: 31 tests passed in2s (`/private/tmp/weibo-tags-focused.log`). Includes existing account library and status-bar tests.
- Deleted-only bridging is bounded to five pages per operation; if no visible result or end is found, show a retryable error instead of unbounded requests or a false empty result. This is an explicit request-budget guard.
- Final: 933 tests passed (47s), clean analyze (4.4s), Android Debug Gradle12.5s and iOS Simulator Debug Xcode16.6s passed. Roadmap and `docs/favorite-tags-2026-11-28.md` updated. No real tags created/edited; no custom-tag account was available for live verification.
