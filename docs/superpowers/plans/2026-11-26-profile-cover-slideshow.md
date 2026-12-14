# Profile cover slideshow implementation plan

**Goal:** Preserve single-cover behavior and automatically fade through multiple profile covers.

**Architecture:** The official desktop consumer splits `user.cover_image_phone` on semicolons (`coverImages` computed property in the saved `desktop-index-Xve1TSN5.js`). Parse that exact field from mobile and optional desktop profile responses, normalize existing crop URLs and deduplicate. A focused header widget owns its slideshow timer; the page owns a notifier for the currently displayed URL so the back button samples the matching image.

**Constraints:** Keep the existing 150 logical pixel cover height and width-fitting image layout. No new package, banner, settings or App-only endpoint. Use a five-second interval with a half-second fade. Pause offscreen, on covered routes, in background and when reduced motion is enabled. Dispose timers and listeners. Single/empty covers remain static; unavailable images must not cause an unbounded rapid retry loop.

- [x] Parser: add a failing multi-URL regression, then preserve ordered normalized cover lists on mobile/desktop while retaining the existing first-cover getter.
- [x] Slideshow: verify timed advancement, one/zero images, background and hidden-header pause, source-list changes, reduced motion and failed image fallback with controlled image responses.
- [x] Profile integration: prefer the richer mobile/desktop cover list, preserve dimensions, and synchronize back-button sampling with the displayed cover. Refresh invalidates old timers and data generations.
- [x] Run focused and full tests, static analysis, and the iOS build. Record evidence and live verification limits.

Live Codex browser inspection was blocked when the public profile redirected to `passport.weibo.com`; automatic approval denied access to that authentication origin. Continue using the already saved official consumer source and local tests, without bypassing that rejection.


Ruling: prefer the longer explicitly returned cover list, retaining mobile on equal length. Do not append mobile and desktop versions of the same cover, which could manufacture a slideshow from alternate image crops. No new endpoint is needed; desktop enrichment reuses the existing verified profile request.

The parser regression first reproduced a semicolon-joined URL being treated as one image. The ProfilePage regression first reproduced a static first cover after five seconds. An independent read-only review identified a concurrent current-image/preload failure that could leave a blank despite a healthy third image; response-gated regression reproduced it and passes with the unified idempotent failure handler. Focused tests cover static empty/single, foreground/route/offscreen visibility, reduced motion, source changes and failed-image retry bounds.


Verification — 2026-11-26: 564 unit/widget tests passed; static analysis reported no issues. The normal iOS simulator app compiled and started successfully with installed data preserved. No live multi-cover profile acceptance is claimed: Codex browser navigation was rejected at the authentication-origin redirect. No alternate browser or credential route was used to bypass that rejection. No account or social write was performed.

Follow-up — Add “View cover” / “查看头图” to the existing profile overflow menu when covers are available. Reuse ImageViewer with the current slideshow image as the initial page and a snapshot of the returned cover URLs, without inventing original-image URL variants. Single/multiple/absent cover widget cases verify menu availability, current-page opening, swiping, and the paused underlying slideshow.

Follow-up verification — 2026-11-26: all 567 tests passed; flutter analyze reported no issues. This follow-up uses widget validation and does not claim a new native-device or live-browser acceptance run.
