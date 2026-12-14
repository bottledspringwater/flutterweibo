# Super Topics Implementation Plan

> Execute the user-approved feature list continuously with isolated file ownership and regression tests.

Goal: Native supertopic discovery, detail, tabs/feed, followed list, manual follow/check-in/publish, offline continuity and rules.
Architecture: A dedicated supertopics module parses official container responses and follows supplied channel identifiers. Shared post cards, details, composer, pagination, per-account storage and existing transports remain authoritative. Root integrates navigation/localization/transport; read API, writes and native pages are separate implementation tasks.
Tech Stack: Flutter/Dart, Material 3, existing secure sessions and local reading storage.
Spec: User-approved three-stage feature list in this chat; docs/interfaces/mobile-h5-supertopic-2026-11-14.md.

## Constraints
- Android 10 / iOS 15 remain supported; Chinese/English text use ARB.
- Preserve all current real logins. No actual follow, check-in or publish during testing.
- Do not guess container IDs or claim unverified write endpoints work. Dynamic channels come from server data.
- Shared AutoPagination/PaginationFooter, independent account/container/query cursors, no write auto retry.
- Ordinary topics and supertopics have separate routes. Offline copies cannot grant stale posting privileges.

## Tasks
- [x] Read API: summary/metadata/search/followed list/channels/rules/media containers; tests for real shapes, malformed/empty/repeated cursors.
- [x] Write API: verify official follow/unfollow/check-in/publish contracts, capability/state checks, account guards and result verification; mock regressions, no social writes.
- [x] Native pages: discovery/search/followed tabs, detail/feed/channel switch, media opens, manual action menus and composer; UI regression tests.
- [x] Integration: global search and supertopic entry, safe link routing, bilingual strings, host/path allowlists, local cache integration.
- [x] Review: source evidence, stale account/offline data, permission failures and partial metadata. Run whole suite, analysis and both native builds.

## Review focus
- Missing metadata/action capability must not masquerade as working writes.
- Account switch invalidates pages, queues and offline ownership.
- Search/channel changes invalidate pending responses; duplicate cursor stops auto loads.
- Cache renders immediately while live refresh updates changed/deleted content.
- Draft images and target topic survive validation errors; ambiguous write result never auto retries.

## Verification — 2026-11-22
- 413 local tests passed; full Dart analysis found no issues.
- Android 10 and iPhone Air / iOS 27 native compilation passed. Existing sessions were preserved with `--no-uninstall` during read-only integration acceptance.
- iOS sample: search 2, discovery 32, followed 20; mobile root 15 + continuation 15, selected filter 10; forced mobile failure with real desktop transport returned 8 + continuation 8.
- Android sample: search 1, discovery 20, followed 0; mobile root 15 + continuation 15, selected filter 10; real desktop fallback 8 + continuation 8, selected desktop channel 8, fresh action state accepted. These counts describe separate installed app sessions; they are not cross-account equality assertions.
- Codex browser: corresponding mobile page returned 432 while desktop rendered metadata/posts/four categories. Website testing is now recorded in AGENTS.md as Codex-browser-only.
- Actual live follow/unfollow/check-in/publish writes were not submitted. Verified source contracts, payloads, confirmation states, permission/account changes, upload behavior, busy handling and no-auto-retry behavior with mock tests; native integration only reads action state.
- Independent review fixes: channel-specific and nested filters; action lock vs pagination; recursive feed-group classification; continuation header retention; fresh refresh removes stale notice/rules; current search page_id rows without scheme.
- Final normal `lib/main.dart` builds and nonresident launches completed successfully on both installed simulators after integration tests. No native screenshot-based visual acceptance is claimed; layout/navigation behavior is covered by widget regressions.
