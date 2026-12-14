# Membership List Coverage Implementation Plan

**Goal:** Complete account-list identity rendering and add a persistent global membership display switch.
**Architecture:** Shared UserIdentity models/UserName renderer; device-level IdentityDisplaySettings at display time; existing list APIs and subscription snapshots carry identity.
**Spec:** ../specs/2026-11-29-membership-list-coverage-design.md
**Tech:** Flutter3.50.0, existing Material UI and FlutterSecureStorage, no new dependency; repository is not Git, edit in place.

## Work boundaries

- Root: lib/identity/identity_display_settings.dart, user_name.dart; main.dart startup/scope; client_shell.dart setting; localization; post_actions.dart BlockedUser+blocked_users_page.dart; related tests and documentation.
- List worker: search API/page, profile_people_page, new_followers API/page and tests. Adds SearchUser.identity default unknown; record identities explicit.
- Subscription worker: subscriptions API/page/store, all SubscriptionUser construction sites and related tests. Uses SearchUser.identity interface from list worker; no edits to search files.

## Tasks

- [x] Write/observe failing preference and renderer tests; implement global showMembership (default true), startup restore, queued writes/rollback and scope. Add setting UI with concise Chinese/English and save-failure feedback.
- [x] Write list/API regressions, implement search/follow/follower/new-follower identity propagation and shared rendering; preserve pagination and navigation.
- [x] Write subscription persistence/API/UI regressions, carry identity through following/search/local selection and cache; preserve existing relation semantics and old snapshots.
- [x] Root blacklist regression and integration, parse only structured available user fields and use UserName. Audit other SearchUser/account model consumers for identity loss.
- [x] Review changes and fix meaningful findings with regressions; run focused/full tests, analyze, Android/iOS Debug builds; update roadmap and durable results.

Final evidence: full951 passed50s, analyze clean3.5s; Android Debug Gradle46.3s, iOS Simulator Debug Xcode37.8s. Independent review clean after category-aware merge, current-response writeback and owner-shared subscription store regressions. See ../../membership-display-2026-11-29.md.

## Review focus

All shared UserName locations obey toggle including cached/detail/quoted content; certifications remain visible. Startup restored-off avoids a member-icon flash. Display-only toggling does not mutate cached identity or account permissions. Unknown fields do not invent badges, explicit revocation survives merges. Failed/rapid preference writes settle on durable latest state. Subscription migration does not clear selections or leak identity across owners.

SDK `/Users/yu/Documents/Codex/2026-10-01/codex-2/work/flutter-migration/flutter/bin/flutter`. No uninstall, login clear, external social write, or native dependency upgrade.
