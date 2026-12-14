# Own-post pin/unpin

User requests the roadmap item: own posts can be pinned/unpinned from detail overflow, with permission checks and write-after-read confirmation. Continue autonomously; no arbitrary real social writes or changes to existing login. Work in place (no Git repository).

## Official contract and evidence

Saved official desktop bundle `work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js`, `setTopMblog()` at character4089377: POST `/ajax/statuses/setTopStatus` or `/ajax/statuses/cancelTopStatus`, `{mid:id}`. Client success checks `ok` and `result`. Own-post menu offers pin only for visible.type0, or unpin when isTop true. Membership/count limits remain server-authoritative; do not invent local VIP restrictions. Root Codex in-app browser read-only check on2026-11-28 confirmed the existing account's first old profile post exposes “取消置顶”. No pin button was invoked. Direct JSON-page API navigation returned Forbidden; actual endpoint mutation/permission readback remains device/account verification.

Profile source is `/ajax/statuses/mymblog?uid=owner&page=1&feature=0`; official client uses list and isTop (defaultfalse in ordinary profile rows). Detail/show may omit the profile-specific flag or return a contextual false, so use the unfiltered profile first-page pin set. Reject failed/malformed/empty/foreign-author rows and conflicting explicit profile flags rather than interpreting failed loading as no pins. Inspect all rows; do not assume one pin slot. An old target absent from a successful nonempty unfiltered first page is not among that page's pin set. This is an explicit protocol assumption based on official profile ordering; real multiple-pin accounts remain a verification case.

## API

Create lib/detail/post_pin_actions.dart exported by post_actions.dart, extending PostActionsApi:
`Future<PostPinResult> setPinned(String id, bool pinned, {required String expectedUid})`.
Result: WeiboPost post; Map<String,bool> pins; int observedAt (microseconds epoch); int? mobileGeneration/desktopGeneration.

Share existing withPostingSession single-write/account lock. Require matching verified desktop identity and guardedDesktopPost. Re-read own target and profile pin set before sending; pin requires explicitpublic visible.type0 unless already pinned. If already target state, return verified no-op. Check both session generations before reads and inside guarded send. Explicit server denial preserves the denial; malformed/uncertain ack, generation changes after dispatch or failed/mismatching readback yields concise unconfirmed error and never locally flips state. Verify target state using fresh authoritative reads after ack. Result pins includes target and previously pinned IDs now absent, handling replacement without assuming one slot; other authors never affected. Safe fixed diagnostic event postPin, no IDs/bodies/credentials.

## UI

Detail overflow: Pin/Unpin own posts, using effective post/fallback known pin state, pinonlypublic or cancelalreadyPinned. One direct action like official; no new permission or confirmation prompt. Busy guard existing `_mutating`; errors keep menu/post state. Success applies verified pin metadata to the current detail body, preserving expanded text and media, then short localized toast. Session/cache generation guards before applying results. Existing edit/delete/visibility behavior retained; pinned blocks visibility until verified unpin. Native transport adds only the two exact official paths, using existing JSON, cookie/XSRF and delayed-dispatch guards.

## Cross-page/cache state contract

WeiboPost adds nullable pinnedObservedAt; typedef PostPin=({bool pinned,int observedAt}); `post.pin` returns only when both pin and observation known. Ordinary JSON pin flags remain contextual and do not receive a verified timestamp; only checked profile/mutation observations can override all placements. Snapshot roundtrip old fields compatible. `applyPostPin(WeiboPost,PostPin)` in post_snapshot.dart copies every other field including identity/media/retweet/audience.

ReadingStore adds bounded owner-scoped `pins` notifier; resets/disposes with owner. `updatePost` incorporates observed pins. `Future<void> updatePins(String uid,Map<String,bool> pins,{required int observedAt})` updates visible notifier synchronously, then patches only pin metadata of existing canonical cached posts, preserving bodies/media and current owner/generation. Max300 patches in notifier. PostCard listens and applies newer patches, including metadataFallback pinned true overridden by explicitfalse. Detail root adds equivalent listener/application. Cache invalidation/replacement never rewrites unrelated post text or another account. Preserve chronology in ordinary timelines; profile visual badges update immediately, server page order refreshed through existing profile refresh behavior rather than moving arbitrary posts in all timelines.

Opening or refreshing the own unfiltered profile optionally re-reads the desktop first-page pin set. `updateProfilePins` clears prior verified own pins absent from that complete observation, including persisted pins after reopening. It only patches pin fields, retains newer observations and checks owner/cache/session generations. The observation timestamp is captured before the read so a slower profile refresh cannot undo a newer mutation. A failed refresh preserves existing metadata; no background polling is added.

## Verification

RED→GREEN API fixtures: exact method/path/payload, public/owner/identity, missingmetadata/profile fallback, no-op, permission rejection, missingack, mismatching readback, wrongaccount/generation including delayedguard, postreplacement/multiplepins, busy singlewrite. Widgets: own-only menu, scope, togglelabel/badge, errors, duplicate taps, English and stale fallback. Cache: roundtrip old/new, canonical metadata-only updates across containers, owner resets/late writes, card listeners/fallback. Full Flutter tests/analyze and Android/iOS Debug builds. No actual account pin/unpin mutation performed unless a specific target is authorized; document live permission/readback limits honestly.
