# Offline Expansion Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans for inline execution task by task. Steps use checkbox syntax for tracking.

**Goal:** Extend existing offline storage compatibly into profile pages, shared media, read-later and explicit downloads with unified usage.

**Architecture:** SQLite owns canonical account-scoped post records and document references. ReadingStore remains the public facade; legacy JSON imports lazily with verification and fallback. Binary media stays on disk under unified accounting with protected manual-download references.

**Tech Stack:** Flutter/Dart, sqflite, sqflite_common_ffi for actual SQLite tests, existing HTTP and media players.

**Spec:** docs/superpowers/specs/2026-11-26-offline-expansion.md

## Global Constraints
- Preserve old timelines, anchors, history and messages; no login/draft/subscription rewrites.
- 32–1024 MB selected budget; manual downloads protected, source/query/account paging isolated.
- Shared AutoPagination/PaginationFooter, short bilingual ARB strings, no system safe-zone blur.
- Existing workspace has no Git repository; work in place, retain task evidence and do not fabricate commits.

## Review Focus
- Migration failure never masks the original JSON or silently discards an anchor.
- Partial post responses do not erase full text/media; pinned placement stays per list.
- Account changes and cleared caches reject pending reads/downloads.
- Actual streamed bytes and protected files participate in quota decisions.
- A failed Live Photo/video or partial download never gets a complete badge.

### Task 1: Shared documents and canonical posts
Files: create lib/reading/offline_database.dart, test/offline_database_test.dart; modify reading_store.dart and test support.
Interface: OfflineDatabase.read/write/remove/clear/close; snapshots retain their existing Map shape. ReadingStore routes JSON snapshots through it with lazy legacy import.
- [x] RED tests: same post across history/latest shares one record, owner separation, per-reference pin, rich/partial merge, transactional persistence and legacy restore.
- [x] Implement schema, safe merge, reference reconstruction, GC and compatibility facade.
- [x] Run database and existing reading tests; record evidence.

### Task 2: Unified quota, messages and profile cache
Files: reading_store.dart, messages/message_cache.dart, profile/profile_cache.dart, profile_page.dart, main.dart.
Interface: ReadingStore usage by category and snapshot namespaces; optional shared ReadingStore in MessageCache; ProfileCache stores exact metadata/list scopes.
- [x] RED tests: legacy messages import, quota includes messages, profile cached first/network failure/owner switch/filter isolation.
- [x] Implement hydration before online reads, persist main and dynamic lists, preserve error/retry and exact cursors.
- [x] Run targeted tests and prior profile/message suites.

### Task 3: Shared media and explicit download engine
Files: reading/media_cache.dart, cached_image.dart, offline_library.dart; image/video/profile widgets.
Interface: resolve local media or stream download, account-scoped full-URL keys, bounded downloads, download status/progress and protected references.
- [x] RED tests with streamed responses at the HTTP boundary: concurrent dedup, restart, overflow, interrupted/live-pair failure, owner/clear invalidation and shared-file deletion.
- [x] Implement atomic files, quota reservations, retention and local playback/image display; preserve network fallbacks.
- [x] Run media and existing live/photo/video regressions.

### Task 4: Read-later and offline management UI
Files: reading/offline_library_page.dart, storage_page.dart, post_detail_page.dart, client_shell.dart, main.dart, ARBs.
Interface: local saved-post lists and download actions use existing PostCard/detail routes; settings opens usage, limits and cache/download removal.
- [x] RED widget tests: add/remove saved item, explicit download status/retry, navigation, quota and owner isolation.
- [x] Add detail menu actions, My entry and categorized storage UI; generate localization.
- [x] Run focused UI and navigation tests.

### Task 5: Integration, verification and documentation
- [x] Run full suite and static analysis; fix behavioral regressions with failing tests.
- [x] Build Android Debug APK and iOS simulator app; keep installed user data intact.
- [x] One fresh review of whole implementation, address important findings with RED/GREEN tests.
- [x] Update roadmap/context and record real evidence, boundaries and remaining manual checks.
