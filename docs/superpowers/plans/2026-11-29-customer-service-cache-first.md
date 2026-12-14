# Customer service cache first implementation plan

> **For agentic workers:** Use superpowers:executing-plans inline, following the user's standing autonomous execution instruction. No Git repository is available; retain verification evidence in the workspace.

**Goal:** Opening, reopening or resuming the confirmed customer-service chat produces zero automatic history requests.

**Architecture:** A stable account policy at the real ChatApi boundary rejects implicit reads. ChatThread renders existing account-scoped cache and avoids automatic requests; explicit refresh and older-page reads require a concise confirmation, with one-call intent. Successful user sends retain their normal readback.

**Tech Stack:** Existing Flutter, material_ui, localization, MessageCache and AutoPagination.

**Spec:** ../specs/2026-11-29-customer-service-cache-first-design.md

## Constraints and review focus

- UID 2016713117 is the confirmed public service account, not a private user. Same numeric group ID and matching nickname on other IDs do not trigger protection.
- Empty cache, short cache, reopen, lifecycle resume, two-minute polling and old-page auto-fill must all produce zero requests.
- Cancelled confirmation, expired account and failed explicit read must not create hidden retries; confirmation grants one call, never persistent auto-sync.
- Real user sending is separate from passive viewing; preserve drafts and successful-send readback.
- No more live bot history calls to prove the fix; native acceptance records the transport requests on opening the actual cached thread.

## Task 1 API and chat behavior

Files: lib/messages/chat_api.dart, lib/messages/chat_pages.dart, localization sources/generated files, test/customer_service_chat_test.dart.

- [x] RED: real ChatApi transport counter rejects implicit service reads but permits explicit reads; normal/group/renamed account policy boundaries. Real ChatThread with real disk cache remains readable across open/resume/timer/scroll/reopen without network; refresh cancellation and confirmation grant zero/one read, with no later timer read. Initial three regressions failed on actual unwanted reads.
- [x] GREEN: add policy and one-read intent, guard UI lifecycle/automatic paging, preserve explicit older loading and send readback, add concise localized confirmation/cache boundary.
- [x] Verify targeted tests, full suite and analyze. Final 42 related and 994 total tests passed, analyze clean. Search/cache race/photo-send stalls were reproduced before fixes.
- [x] Build iOS/Android debug and restore the normal iOS app package without opening customer service. Both builds passed; same bundle ID installed, no launch or data clear.
- [ ] **Deferred by user, do not execute automatically:** actual iOS open/reopen/background/resume acceptance. User explicitly said they will request this manually later. The attempted acceptance was stopped during Xcode build and reported `No tests ran`.
- [x] Review change against the above failure modes, update roadmap and audit, record actual results. Fresh reviewer identified two P2s, both fixed through RED/GREEN. Candidate/observer diagnostic remains opt-in and its intentionally interrupted observation is not reported as a passing run.

## Review and rulings

- Fresh independent reviewer found two P2 issues: search paging buttons bypassed the confirmation path and did nothing; fast explicit reads could replace slow-to-restore older cache. Both received failing regressions before fixes. Search now shares confirmation and disables automatic service paging; all reads wait for one cache restoration barrier.
- Cache barrier completion is tracked to avoid re-awaiting an already-complete future across widget-test async zones. The existing photo-send regression reproduced a five-second timeout, then passed with the completed fast path. The bounded wait remains in that regression to catch another stalled send.
- User clarified that the end-of-session notice may take one or two hours and is irrelevant. The inbox observer was intentionally interrupted; no more bot history calls or end-notice waiting are required.
- Normal app installation restoration preserves the existing bundle identifier and data. No actual customer-service view or lifecycle test is permitted until the user explicitly asks.
