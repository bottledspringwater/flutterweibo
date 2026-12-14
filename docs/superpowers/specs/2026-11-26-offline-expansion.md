# Existing offline storage expansion

Authorized by the user's request to extend and implement the existing offline system in order, following the preceding architecture discussion.

## Intent and decisions

Keep latest timeline snapshots, gaps and anchors, the 300-entry history, and private message snapshots readable. Add shared account-scoped post storage, profile offline pages, shared media disk caching, a local read-later list and explicit offline downloads. Existing login, drafts and subscription selections are outside cache management.

Approaches considered: extending independent JSON files is simpler but retains repeated post copies and whole-file searches; SQLite plus media files provides shared records and transactional snapshots. Use SQLite, retaining the existing ReadingStore entry points and legacy-file fallback. New snapshots reference canonical posts scoped by login owner. Pinned placement stays on each reference; partial text/media cannot erase a richer saved representation. Migrations are verified before removing any legacy source; schema upgrades are transactional.

Read cached profile metadata and each exact list/filter first, then refresh online, preserving saved content on ordinary network failure. Each page uses independent cursors and shared AutoPagination. Cached relationship values never authorize writes. No data from a different login owner may be displayed after an asynchronous account change.

Media files use full URL plus account identity unless a verified stable resource identity exists. Preserve signature parameters and quality variants. Share concurrent requests, cap streams by actual bytes, use temporary files and atomic publication. Cache image variants, avatars, covers, video previews and explicitly downloaded video/Live Photo resources; playback uses a local file when present. Expired stream URLs may be refreshed from the associated post. Do not claim arbitrary streaming manifests or background downloads.

One selected 32–1024 MB cache budget includes reading, media and messages; expose category usage. Automatically evict disposable media and old snapshots, retaining small anchors and explicit read-later/download records. Explicitly downloaded media stays protected; when protected content fills the limit, reject/pause new downloads rather than deleting it. App cache clearing retains explicit downloads; removing a download or explicit logout can remove its account data. Manual offline assets live in app support, excluded from platform backup. Download jobs persist their status and retry safely after restart; partial files are not marked complete. Live Photo needs both resources. Memory remains bounded separately from disk.

## Delivery and verification

Implement in dependency order: storage/migration, profile and messages, media, saved-list/download UI, then integration and native builds. Every step adds behavioral regression coverage. Validate old snapshots, account switching, interrupted migration/download, failed requests, reference deduplication, new edits vs partial records, quotas and retained downloads. Use Codex browser for any live website checks; never clear real login. Native build acceptance does not imply real-device photo or live-account acceptance.
