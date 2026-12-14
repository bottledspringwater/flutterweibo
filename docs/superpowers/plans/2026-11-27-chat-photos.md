# Chat Photos Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans inline; TDD; one fresh final review.

**Goal:** Add direct/group image selection, account-safe upload/send and image message display.
**Architecture:** Dedicated chat upload in WeiboTransport/PostActions; optional ChatApi image send callback; typed image attachment in history/cache; existing picker/staging/viewer.
**Tech Stack:** Flutter, image_picker, existing HttpClient/secure session/SQLite cache.
**Spec:** docs/superpowers/specs/2026-11-27-chat-photos-design.md

## Global constraints
No real social writes/upload without designated test data/recipient, no login resets. Short zh/en ARB labels. Preserve existing paging/shared viewer and no safe-zone blur. One image, GIF/JPEG/PNG, strictly <5MiB. Separate from public post VIP gate. No Git checkout.

## Review Focus
Account/route changes during picker/upload/send; missing/malformed fids and ambiguous sends; deleted/cached image privacy; optional text preservation after failure and refresh; real multipart file field/target and credential destination boundaries. Source evidence is not live acceptance.

### Task 1: Transport/actions and image message data
- [x] RED action tests for direct/group upload targets/fields, nonmember bypass, rejection/malformed upload, UID/generation changes and size/format checks.
- [x] Implement dedicated multipart file upload and account-guarded fids submission; add narrow diagnostics.
- [x] RED parsing/cache tests for image attachments, group aliases and legacy caches; implement typed metadata.

### Task 2: Composer/viewer
- [x] RED widget tests for picker/preview/remove, image-only and optional text sends, failure retention/duplicate taps, receiving/hidden deleted images.
- [x] Implement existing picker/staging plus compact preview/icon and shared viewer; wire production callbacks.
- [x] Run targeted/full tests and analyze.

### Task 3: Review and verification
- [x] One fresh read-only review; fix Important findings with regressions.
- [x] Full tests/analyze, sequential native builds; update roadmap and ledger with live acceptance limits.

## Missing-button report follow-up (2026-11-27 afternoon)

Root cause on the running iPhone Air simulator: installed kernel was dated Nov26 11:25 and contained neither chat-photo-preview nor uploadChatPhoto. Local Nov27 08:20 build contained both, but had not replaced the installed bundle. Native AX confirmed the old input only exposed message text and emoji.

Rebuilt latest source with project Flutter3.50.0 (Xcode build18.4s), installed in place without uninstall, and reopened via Device Hub. Existing login restored. iOS reassigned the app data container path during the in-place update; do not assume container UUID stability as evidence of data retention. Native UI restored the existing feed/account and historical chat contents. Native AX now exposes 添加图片; tapping opens the native Photos selector. No photo was selected/uploaded/sent. Selector left open for the user.34 focused chat/photo/action tests passed. No product code changes required for this report. Android device was not connected; installed Android build was not inspected.
