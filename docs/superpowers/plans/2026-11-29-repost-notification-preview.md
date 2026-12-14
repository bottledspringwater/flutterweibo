# Repost notification reference implementation plan

> Execute inline with superpowers:executing-plans; user authorizes autonomous implementation.

Goal/spec: User's screenshot and request: repost notification rows must show the original post using the existing comment/like reference UI.
Architecture: Reuse MessagesPage._postPreview. For non-comment mentions choose entry.post.retweet; for comments and likes choose entry.post. Original mentions without retweet must not quote themselves. API parsing, snapshots, pagination and navigation remain the source of truth.
Tech: Flutter/material_ui, existing MessagesApi and message cache. Authorized in-place workspace; this directory has no Git repository.

### Task: Select and display the existing reference

Files: lib/messages/messages_page.dart; test/repost_notification_preview_test.dart; existing notification/cache suites.

- [x] RED: Embedded and standalone repost rows, including followingPosts, display original author/text and original thumbnail once; actor body remains once.
- [x] GREEN: Change _postPreview(BuildContext, WeiboPost) and select the original for reposts while retaining comment/like targets.
- [x] Verify original mentions have no self-reference; comment/like references remain unchanged; explicit deletion disables navigation and retains any existing cached quote; quote tap opens original post and correct repost target; snapshot round trip preserves original.
- [x] Run focused notification, mention-complement, pagination and cache regressions, analyze, Android+iOS Debug builds. Capture feasible rendered UI without social writes or session clearing.
- [x] Final fresh source review, record results and update roadmap. No commits/deletions of artifacts in this non-Git workspace.

Completion: Regression detects missing quote before fix, meaningful checks pass, both builds succeed; visual sample documents its exact scope.

Results: work/repost-notification-preview/progress.md, validation-results.json, *-result.txt and layout.png. The visual sample uses synthetic rows rendered by the production widget; no live account acceptance is claimed.
