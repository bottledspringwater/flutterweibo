# Media viewer touch implementation plan

> **For agentic workers:** Use superpowers:executing-plans inline. Steps use checkbox syntax.

**Goal:** Apply the user-approved multimedia interaction proposal to image and video viewers.
**Architecture:** Shared media chrome, drag region and non-opaque Material route; keep existing image/video/offline loading and playback controllers.
**Tech Stack:** Flutter, material_ui, existing video_player; no new dependencies.
**Spec:** docs/superpowers/specs/2026-11-26-media-viewer-touch-design.md

## Global constraints
Preserve original routes/scroll, ordinary system back, Live Photo hold, zoom/paging, video scrubbing, retry/download/offline and owner guards. No login clearing or live writes. No bottom safe-zone blur. No Git checkout exists; retain an execution ledger rather than inventing commits.

## Review focus
Multi-touch and zoom must not accidentally dismiss; hidden controls must not receive taps; video seek controls must not close the route; a root route must rebound; native players must stop when closing starts.

### Task 1: Image viewer interactions and shared surface
Files: create lib/feed/media_viewer_surface.dart; modify image_viewer.dart and image entry points in post_card.dart, profile_page.dart, profile_section_view.dart, super_topics_page.dart. Test test/media_viewer_touch_test.dart.
Interface: MediaViewerController owns visible/drag-enabled state, MediaViewerScaffold supplies overlay chrome, MediaViewerGestureRegion scopes raw single-pointer downward dismissal; MediaViewerRoute uses PageRoute with MaterialRouteTransitionMixin and opaque=false and drag-close fade.
- [x] Write/run RED behavior tests: tap hide/reveal, short drag rebound, eligible drag close with transparent route and preserved scroll, zoom/pan, horizontal paging, two-pointer protection, root rebound.
- [x] Implement the shared surface, integrate image gestures, double-tap zoom and route callers.
- [x] Run focused image/Live Photo/cover tests and full suite; ledger results.

### Task 2: Video viewer integration
Files: video_viewer.dart, post_videos.dart; test/media_viewer_touch_test.dart and existing video/player tests.
Interface: use Task 1 surface/chrome; put only video canvas in gesture region and retain separate playback controls; onClosing pauses/disposes motion before route transition.
- [x] Write/run RED behavior tests: canvas tap hides/reveals controls, progress scrubbing stays in viewer, downward close stops/disposes playback, back works with hidden chrome, Live Photo hold is not dismissal.
- [x] Integrate video controls as overlays, preserve retry, save and original-page actions.
- [x] Run focused and full suites plus static analysis.

### Task 3: Final verification and documentation
- [x] One fresh independent review; fix Important findings with RED/GREEN tests, ledger Minor findings.
- [x] Build iOS simulator and Android Debug sequentially; no installation/data clearing.
- [x] Update context/roadmap and ledger with verified results and physical-device gesture limits.
