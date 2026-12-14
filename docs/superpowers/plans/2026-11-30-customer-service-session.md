# Customer service active session implementation plan

> **For agentic workers:** Use superpowers:executing-plans inline under the user's standing autonomous development instruction. The original implementation respected the user's acceptance deferral; later explicit device-test authorization and completed evidence are recorded below.

**Goal:** A confirmed intentional send unlocks normal synchronization only for the current service chat page; reopening stays quiet.

**Architecture:** Page-scoped identity-bound connection state, a single MessageSync registration and per-call history authorization. No persistent preference or shared API authorization.

**Tech Stack:** Existing Flutter ChatThread, ChatApi, MessageSync, AutoPagination and widget tests.

**Spec:** ../specs/2026-11-30-customer-service-session-design.md

## Constraints and review focus

- Failed, pending, late/disposed or changed-account sends must not unlock another page.
- A successful send unlocks even if its later readback fails; delayed cleanup cannot grant a new identity permission.
- A connected page resumes normally after backgrounding, but timers remain visibility-guarded and are registered once.
- Manual refresh without a send remains one-shot. API defaults remain protected.
- Original implementation phase: no live API probing, opening, lifecycle exercise, sending, or app installation/launch. User explicitly requested device acceptance afterward; see the later record below. Real sending still requires explicit message authorization.

## Task 1 Page-scoped synchronization

- [x] RED: add widget regressions for fresh replies after a successful send, foreground resume and reopen reset; preserve failure, pending, stale and one-shot cases. Initial cases failed on absent follow-up reads and stale replacement authorization.
- [x] GREEN: implement identity-bound connection activation and one-time sync start; route normal/older reads through current page authorization. Preserve cache barrier and ordinary chats.
- [x] Verify targeted and full tests, analyze, iOS Simulator Debug and Android Debug builds. Related 55 passed before review; 31 service/background checks passed after the identity revision fix; final full1003 passed, analyze clean, both builds passed. Fresh reviewer P2 was reproduced in two failing round-trip cases before the fix.
- [x] Update audit/roadmap with the final behavior and local evidence, explicitly keep real acceptance deferred. No device install/launch/interaction or real sends.

## Verification record

- Final full command: `flutter test --concurrency=4 --no-pub` → 1003 passed in 61s. `flutter analyze` → no issues in 3.2s. iOS Simulator Debug Xcode26.0s, Android Debug Gradle29.8s, both exit0.
- The initial default-concurrency full run timed out in the existing `notification_background_runner_test.dart` case `timeout cannot be changed to success by a late read completion`: its 30ms total deadline can expire before the load-entry signal under parallel disk load, leaving the test waiting. Its isolated rerun passed together with the service cases; the final complete suite used concurrency4 and passed. No notification production code or unrelated timeout assertion was changed.
- Fresh review: one P2 stale authorization after API A→B→A. Fixed by a monotonically increasing page identity revision, included in send/read/confirmation stamps. Both pending-send and pending-confirmation regressions RED→GREEN; final suite contains them. No deferred review findings.
- User-facing behavior follows the approved per-page lifetime. Backgrounding the same chat preserves its connection; closing and reopening resets it. Existing polling interval is unchanged, not real-time delivery.
- At implementation completion, actual customer-service opening/sending and device lifecycle acceptance was deferred and opt-in probes were not run. The user later explicitly requested these checks; see completed acceptance below. Do not rerun live sends automatically.

## Later device acceptance, explicitly requested by user

- [x] Native cache open, actual iOS Home/background/resume, route disposal and reopen: 21 existing cached messages rendered, target history transport attempts stayed zero at all three checkpoints; 1 test passed in 25s (Xcode23.1s). The first locked-Mac run timed out and is retained as failed evidence.
- [x] Correct the harness to reject runAsync timeout/null before printing resumed; use the host Navigator for material_ui route disposal. Native retry passed these corrections.
- [x] Restore normal lib/main.dart, build (Xcode23.5s), install without uninstall/data clearing and launch; inspect normal Messages→Chats→service open/reopen and native Home/resume. The service page and cache remain visible. This UI check has no production transport instrumentation; do not use it alone as network-level evidence.
- [x] User explicitly authorized one proposed message to official customer service. One send button activation, composer cleared, outgoing message appeared from server readback. After actual Home/background/resume a new service answer appeared without manual refresh. Closing and reopening showed both from cache; Refresh again prompted the bot-reply warning and was cancelled, proving page-scoped reset. Read-only database check found exactly one approved outgoing and one later service reply (21→23 cached messages). No additional sends. Keyboard capture restored off; normal main client remains installed/launched with empty composer. Device periodic two-minute polling was not separately waited; existing widget regressions cover it.
- Evidence: work/customer-service-acceptance-2026-11-30/native-quiet-retry-result.txt, live-send-result.json and progress.json. Records contain counts/hashes, not raw chat IDs, account credentials or chat exports.
