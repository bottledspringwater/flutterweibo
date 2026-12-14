# Chat subpage and pull-down search

User: merge inbox into notification feed's same-level subpages, hide create-group UI, reveal conversation search by pulling down. Existing conversations, requests, remote/local search, paging, group management and send-target picker remain functional.

Root handles ClientShell notification-mode inline chat tab, no chat-list route push, lazy persistent chat child with separate scroll controller, unread badge and legacy message-layout preference compatibility. Existing alternate user-selected layouts remain supported; default can be notification layout with inline chat. Group/private conversation filters remain inside inbox.

Worker handles ChatInbox only + related tests: remove create-group entry, remove unused private launcher, search initially hidden on ordinary inbox/request list, reveal after deliberate downward drag at top (not programmatic scroll or gesture mid-list). First reveal gesture must not also refresh; subsequent pull refresh works. Revealed input stays usable and scrolls with list, no unsolicited autofocus. Existing send-target picker may keep visible search for task usability. Preserve queries, pagination, errors and account guards. No API changes/new dependencies.

Validation: real widget interaction tests for no route push, tab state retained, chat-scroll independence, hidden creation, reveal/filter/clear, first-pull no refresh and subsequent refresh. Focused tests + full suite/analyze/native builds root; retain honest device-visual boundary. No session clearing/uninstall/social writes.

## Completed verification

Implemented and independently reviewed. Chat gesture suite24 passed, shell39 passed; final full959 passed53s, analyze clean4.7s. Android Debug Gradle13.3s and iOS Simulator Debug Xcode19.2s both exit0. Final files: client_shell.dart, chat_pages.dart, main.dart unread passthrough, typed ARB/generated localization and corresponding tests. No outstanding implementation work. Real-device visual checks remain an acceptance boundary, not a code gap. Implementation record ../../chat-subpage-2026-11-29.md.
