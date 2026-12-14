# Inbox Repair Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans inline. The user explicitly requests continuous work through completion; no further plan approval is needed.

**Goal:** Read real received comments and repost mentions, preserving likes, sessions, and pagination.
**Architecture:** Use domain-scoped desktop JSON transport for comments and repost mentions, mobile transport for the already-working likes. Verify desktop identity with the observed UID endpoint before accepting an inbox; preserve opaque server cursors and reject stale session responses.
**Tech Stack:** Flutter / Dart, existing WebSession and WeiboTransport; no new dependencies.
**Spec:** User requests received comments/reposts/likes; both webpages have messages, App lists are empty. Verified desktop iOS 27 responses have data.comments/data.statuses and next_cursor; mobile session on this device is expired.

## Global Constraints

- Android 10 / iOS 15 minimum; shared Dart UI.
- No password entry, cookie deletion, uninstall, private content or credential logging.
- Likes retain their mobile endpoint.
- A repost mention is not a guarantee of every repost notification; retain visible scope explanation.

## Review Focus

- Desktop session works while mobile is expired: messages remain reachable.
- Mismatched mobile and desktop identities: reject account mixing.
- Filtered repost page is empty but has a next cursor: preserve ability to load more.
- Retry after pagination failure: reuse same cursor and keep visible rows.
- Session changes during request: stale result cannot replace new account content.

## Task 1: API and pagination

Files: lib/messages/messages_api.dart, lib/messages/messages_controller.dart, lib/session/weibo_transport.dart; test/messages_test.dart, test/messages_desktop_regression_test.dart, test/weibo_transport_test.dart.
Interfaces: fetch(MessageKind kind, int page, {String? cursor}); MessagePage.nextCursor; controller load(int page, String? cursor). getJson remains mobile for details; getDesktopJson is explicit desktop transport; expectedUid callback checks any known mobile account.
- [x] Run regression showing desktop comments are lost by mobile-only requests.
- [x] Parse data.comments/statuses; use next_cursor as max_id and preserve string precision; no desktop page parameter.
- [x] Verify desktop identity via /ajax/statuses/config?type=uid&loginUid=; reject absent/mismatched UID.
- [x] Cover retry, cursor repeat, filtered empty page, true empty list, unexpected false payload, and likes.

## Task 2: Integration and login

Files: lib/main.dart, lib/messages/messages_page.dart, assets/login_status.js, lib/session/session_page.dart; focused widget/JS tests.
- [x] Allow opening inbox and testing its own session without mobile-only pre-gate.
- [x] Watch both session generations; provide working session recovery for desktop inbox.
- [x] Replace desktop login verification with the live scalar UID identity endpoint; preserve mobile verification.
- [x] Verify real comment/repost rows and next pages in the actual app on iOS 27.

## Task 3: Verification and delivery

- [x] Finish Android build (Flutter suite 114/114, JS suite 7/7, static analysis clean).
- [x] Run real iOS inbox integration with --no-uninstall; record only counts.
- [x] Restore normal app builds on tested simulators; preserve all sessions.
- [x] Document endpoints, scope, verified counts and remaining limitations.

## Execution notes

No Git repository exists here, so commit/worktree ledger tooling is inapplicable. Source changes stay in the existing authorized workspace. Earlier desktop /ajax/config/get_config diagnostic lacked an identity UID on iOS 18.6; official frontend uses it for feature configuration, whereas the scalar UID endpoint was live-verified on iOS 27. Actual mobile/desktop session results are tracked separately; one simulator does not establish another's login state.

Final review: independent read-only review found two Important issues (late restored identity; wrong account auto-completes recovery). Both reproduced RED and fixed GREEN. Account restoration now precedes inbox opening; API rechecks identity after the request; recovery captures expected identity before web flow invalidation and remains open for mismatched accounts. No Critical findings or deferred minor changes. Repost coverage remains the disclosed mentions subset.

Live final verification: iOS 27 native API comments 14 + 16 new; repost mentions 10 + 11 new. Both actual app message routes rendered entries with an expired mobile session. Integration suite 2/2 passed, with preserved installation data.

Delivery: Android debug APK built successfully; normal lib/main.dart app restored on iOS 27, iOS 18.6 and Android API 29 with successful flutter run exits. No uninstall or session clearing. Android real inbox content was not asserted; real content and pagination verification was performed on iOS 27.

## 后续纠正

以上为旧版桌面优先实现记录，已由 `2026-10-06-mobile-fallback-followup.md` 对应实现取代。旧 iOS 27 数量不是用户所述账号的验收证据，撤回相关修复成功推断。当前消息改为移动优先、桌面后备；真实零条也是有效测试结果。
