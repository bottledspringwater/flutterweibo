# Reading Return Implementation Plan

> For agentic workers: use superpowers:executing-plans inline under the user's explicit implementation instruction and standing autonomy. One fresh review after implementation. No Git metadata is present; edit this workspace in place and retain before-images in the task evidence folder.

**Goal:** Return to the last reading position in Latest and in other users' profiles.
**Architecture:** Shared keyed viewport position capture/restore, one ephemeral Latest return point, account/profile-scoped persistent profile resume snapshots and preferences using ReadingStore.
**Tech Stack:** Existing Flutter/material_ui, Sliver lists, offline SQLite, localized ARB and widget tests.
**Spec:** ../specs/2026-11-30-reading-return-design.md

## Global Constraints
- Preserve new posts, auto pagination, route/state isolation and concise Chinese/English copy.
- No shuffled following-feed undo; no new backend refresh or bottom safe-area blur.
- Profile record/show switches are independent, per owner and viewed UID; do not expose on self.

## Review Focus
- Lazy lists and changing row heights must recover the same item and screen offset.
- Missing/removed target uses a surviving neighbour; restoration cannot resurrect a known restricted target.
- Account or section changes while disk reads/restoration are pending must abort old results.
- Reopening starts at the top; automatic initial layout and refresh must not overwrite the previous saved position.
- Disabling recording persists even across queued position writes; hiding display keeps recording.

### Task 1: Shared viewport and Latest return
Files: create lib/reading/reading_position.dart; modify lib/feed/feed_list.dart and localized ARB; tests test/reading_return_test.dart.
- [x] Add a widget regression using real FeedController/ReadingStore: scroll, refresh, jump to newest, return to exact prior item and y coordinate while new posts remain.
- [x] Run and observe missing return behaviour, then implement keyed capture/restore and Latest entry.
- [x] Test no movement/no entry, owner reset, missing target and delayed geometry as appropriate.

### Task 2: Persistent profile resume
Files: create lib/profile/profile_reading.dart; modify profile_page.dart, profile_cache.dart, profile_section_view.dart and controllers only where needed for restoring saved pages; tests test/profile_reading_test.dart.
- [x] Add failing widget/storage regressions: reopen at top -> continue -> saved row/y, independent show/record switches, per UID/owner/scope, same canonical posts and deletion fallback.
- [x] Implement local snapshots, guarded writes, context restoration, keyed section items and menu switches.
- [x] Verify old caches, original filter, self-profile exclusion and late results.

### Task 3: Verification and evidence
- [x] Run related tests, full flutter test --concurrency=4 --no-pub, flutter analyze, Android and iOS Simulator Debug builds where toolchains are available.
- [x] Fresh review and RED/GREEN fixes for material findings.
- [x] Update roadmap and task evidence with real checks and limitations, leave the normal app build target.
