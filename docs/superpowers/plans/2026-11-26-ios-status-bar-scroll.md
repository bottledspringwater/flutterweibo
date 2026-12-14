# iOS status bar return to top

Restore the native iOS status-bar action for custom scroll controllers. Keep Android unchanged and do not refresh, fetch newer posts, or move hidden pages.

- Reproduce the real `flutter/status_bar` event against the root shell; cover active destination selection and no refresh.
- Add a shared WidgetsBindingObserver adapter for custom controllers. Resolve the controller when the event arrives; ignore hidden routes, disabled embedded handlers, dialogs, drawers, and detached lists.
- Connect the shell, standalone search/subscriptions/supertopic lists, profile, post detail, and bookmarks/likes. Existing default primary scroll views retain Flutter's built-in behavior.
- Verify active root and per-page lists, preserved hidden offsets, modal blocking and disposal. Run the full suite and analysis, build/start iOS without removing installed data, and check the native gesture if available.


## Implementation and verification

The root shell resolves the active feed, notification/account list, or root-tab controller at event time. Standalone custom-controller pages use the same adapter; embedded pages delegate to the shell. The adapter uses WidgetsBindingObserver and does not replace the global status-bar channel. Route visibility, TickerMode, popup routes and drawer state gate handling. Animations go to minScrollExtent rather than assuming zero, so a latest-timeline segment prepended above its anchor still reaches the real beginning. Return-to-top invokes no refresh.

Subscription feed and account-management lists now have distinct PageStorage and pagination identities. A regression exposed restored account offsets overwriting the feed position, and then stale pagination metrics across the mode change; separate list scopes fix both.

The initial native-channel regression failed with offset 500 instead of 0 before the fix. Current full unit/widget suite: 553 passing; static analysis clean. Coverage includes root destination selection with gesture settings disabled, background-route/drawer/menu suppression, standalone search/profile/detail/supertopic/bookmarks, subscription mode changes and negative scroll extents. The iOS build and native gesture result are recorded below when complete.


## Simulator boundary

The updated normal app built and launched successfully on iPhone Air / iOS 27.0 without removing installed data. CUA could inspect Device Hub and activate the app's bottom Home item, visibly returning the list to its beginning. Coordinate clicks on the system clock failed twice with `noWindowsAvailable`, including after raising the window. Therefore this is not recorded as acceptance of the actual UIKit status-bar touch. Native channel dispatch is covered by regression tests; physical-device tap acceptance remains pending. No session was cleared and no social writes were performed.
