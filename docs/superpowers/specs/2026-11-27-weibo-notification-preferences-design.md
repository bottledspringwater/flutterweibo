# Follow Weibo notification preferences

User decision: read and follow Weibo settings; display notification presentation in Settings; do not offer writes to Weibo.

Approach: extend existing Flutter notification UI with a typed, read-only official preference controller. Keep system notification permission/category switches independent. Fetch GET /ajax/setting/getSettings only after GET /ajax/statuses/config?type=uid matches the verified account, and recheck the session stamp before returning. No setBatch call. Cache per UID, retain last confirmed settings on network failure and label cached data. Unknown values remain unknown. Check at verified login/resume with a six-hour cache interval and force refresh when opening notification settings. Never log preference responses or credentials.

Supported mappings are grounded in captured official desktop source: at_me/comment 1=dot, 2=followed users numeric and others dot, 3=all numeric; in_like 1=dot,2=numeric; block_query/query_receiver/query_remind_type govern unfollowed DMs; groupchat_notify_receive/chat_group_notify govern groups; green_mode explains managed settings. Do not claim these cover every native app push option. Keep unknown raw fields in account cache for future adapters without automatically exposing arbitrary fields.

Message tabs show numeric badges only for confirmed all-numeric modes with a known unread count. Followed-only aggregate counts stay dots because unread API has no proven audience split. Main navigation stays a summary dot. Settings displays the official mixed mode with a short fallback note. Notification settings retrieval never opens login, clears cookies, or blocks other settings.

Tests cover field types/unknown values, verified-account GET-only requests, cross-account races, stale cache and partial data, numeric/dot display, readonly settings and existing notifications. This directory has no Git metadata, so edit in place without commits/worktrees. Live account acceptance is pending because Codex browser is logged out.
