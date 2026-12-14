# Stream save implementation

1. Shared verified HLS/DASH plan and controlled segment downloader with tests before production. Inputs bounded; master/MPD recursion, URLs, ranges, timeline and encryption explicitly validated. No real user sessions.
2. Minimal FFmpeg local-file remux adapter, dependencies and binary fixture validation; command arrays/local-only protocol whitelist and session-specific cancel.
3. Integrate MediaSaver gallery/share and MediaCache/offline reservation, progress, cancel, failure/retry. UI concise, use existing components. Preserve private export and Live Photo.
4. Independent review; full tests, analyzer, Android and iOS simulator builds; synchronize task files to archive and update roadmap/evidence with actual supported formats and limitations.

Current workdir /Users/yu/Documents/Codex/weibo-client; SDK /Users/yu/Documents/Codex/flutter-sdk. Existing separate thread Goal is blocked on unrelated chat search protocol and cannot be replaced by create_goal; keep this task's progress in docs/work evidence without marking the older goal achieved. No real-device installs, no GitHub operations.
