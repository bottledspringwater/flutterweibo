# Native supertopic read contracts

Implemented in `lib/supertopics/supertopic_api.dart`; verified with official source, isolated fixtures and read-only native acceptance. No account cookies, UID values or real post content are recorded here. Browser page-render evidence and native API acceptance are recorded separately.

## Source evidence

`work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js` contains these consumer functions:

- `PublisherTopicSearch` calls `GET /ajax/stopic/cates`, then `GET /ajax/stopic/list` with `sort_id` equal to the selected returned category ID, `keyword`, and `page`. A nonempty keyword selects `sort_id:0`. It renders `data[]` fields `image`, `title`, `description`, `scheme`. Native iOS acceptance on 2026-11-22 found current rows use explicit `page_id` plus `st_url`/`st_scheme` and omit `scheme`; the parser accepts the returned page ID and retains the older verified link form. The top level `count` is the final page number. The UI text says publishing to an unfollowed topic automatically follows it, so this picker searches global topics and is not a followed list.
- `CardVisitedSuperTopic.toAll()` opens `/u/page/follow/${uid}/231093_-_chaohua`. `FollowsList` routes that tab to `FollowCard`. `useFeedData()` calls `GET /ajax/profile/topicContent` with `tabid` and page; consumes `data.fixedData[].list`, `data.list`, `max_page`, `next_cursor`, `name`, `pageType`. `TopicFeedCard` renders `link`, `pic`, `title`, `content1`, `content2`, `following`, and uses `oid` as page identity. This supplies the exact followed-topic contract without guessing a container ID.
- The separate `GET /ajax_proxy/chaohua/pcmain/objs` consumer is named `CardVisitedSuperTopic`; it is recently visited data and is not treated as followed.
- The desktop route table declares `/page/:id` as the native supertopic page and a `/p/:pageid(100808...)` management route. Only full explicit `100808...` IDs become topic routes.
- Chaohua header rendering reads `headerData.desc_more[]` objects with `desc_num` and `desc`; the native parser preserves quantity and label alongside the mobile string form. Group rendering consumes `groups[].items[].data` information cards of `card_type:"41"` and renders `item_name` plus `item_content`. Native code recognizes notice/rules only when such an information card's `item_name` or title explicitly identifies 公告, 规则 or 公约; bodies are normalized to plain text and distinct sections are retained.
- The Chaohua main page calls `GET /ajax_proxy/chaohua/page` on mount with `{flowId: route.params.id, lcardid:''}`. Its top-level `header.data` supplies `oid`, `nick`, `portrait`, and `desc_more`. `ChaohuaBanner` receives `headerData: header.data` and renders `headerData.portrait`; the mini banner also reads `header.data.portrait` (not the separate generic topic-list `avatar_img` field).
- Top-level `channelInfo.channels[]` supplies `title` and `flowId`, with `channelInfo.channelConfig.selectInfo.flowId` selecting a tab. Category `card` type121 `data.filter_group[]` supplies `name` and `containerid`; the filter consumer emits that container ID and the main consumer sends it as `flowId`. Feed records are `items[]` with `category:'feed'` and the post in `data`; category `group` recursively contains `items`.
- Continuation uses the exact top-level `moreInfo.params`, merged over `{flowId:active,lcardid:''}`. There is no invented page increment. The native cursor retains scalar query values plus private source/root/target/flow scope markers, never sent over HTTP. Repeated cursors stop. Private channel targets encode both root identity and exact server flow ID; cached summary IDs match the requested private target. An incompatible cursor is rejected before I/O.

`work/frontend_trace_2026-10-09/sources/mobile-page.2384b881.js` supplies:

- Generic page GET `/api/container/getIndex` preserves the selected server `containerid`, `page_type`, `page`, `since_id`. The next page reads `pageInfo` or `cardlistInfo` cursors as returned, without synthesizing an increment.
- `channel_list` uses `name`/`containerid`; `card121.filter_group` uses `name`/`containerid`. Native code preserves server targets, including other container families, and never constructs a media or sorting suffix.
- `PageCover` renders `page_title`, `portrait`, `desc_more`. Native code also retains `desc` and `rawPageInfo`.
- `card47` renders `pics[].pic_middle`; its gallery uses `pics[].mblog.pic_infos[pic_id].large` or `pics[].pic_big` as the original image. Native album results expose images separately and do not fabricate posts.

The earlier live mobile metadata/channels/since_id checks are in [mobile H5 evidence](mobile-h5-supertopic-2026-11-14.md). That capture did not preserve full mobile supertopic search parameters; this implementation uses the exact desktop global picker request instead.

## Safety and paging

Followed reads accept an optional `expectedUid` callback. When supplied, the API checks the selected account against `/ajax/statuses/config?type=uid&loginUid=...` before fetching, and rejects account changes while a response is pending. The owning app supplies this callback. Discovery follows the first returned category exactly as the official picker does. Search always derives query and sort ID from the active method arguments, so a foreign cursor cannot replace the search term or category.

Details stop on empty/zero/repeated cursors and on empty rendered content. Lists deduplicate full topic IDs. Followed fixed rows are merged on page one only; `max_page` is authoritative when supplied, otherwise continuation requires a nonzero `next_cursor`. All requests are GETs.

2026-11-26 paging regression: the detail and topic-list widgets previously discarded a valid new cursor when a continuation contained only existing IDs. This reproducibly stopped after the second request even when a third page was supplied. They now deduplicate/update rows independently of cursor progress. A new, unseen server cursor remains usable across overlapping pages; missing and repeated/cyclic cursors still stop. Widget cases cover both an overlapping post page and an overlapping topic-list page followed by new content. This is a local reproduction, not confirmation of the exact response on the reported device.

As of 2026-11-22, the coordinating agent observed the sample mobile page fail with error432 while its corresponding desktop supertopic page rendered metadata, posts and tabs in the Codex built-in browser. This is page-render acceptance, not a saved API JSON fixture. The native API now falls back to the source-verified desktop contract only for a root first-page mobile failure or unusable empty structure. A mobile child or continuation failure never restarts the unrelated desktop first page. Once a desktop result supplies its next cursor or a server channel, subsequent requests stay on that transport and preserve its exact flow and pagination parameters. Mobile continuations retain `page_type`, `page` and `since_id` together, with `page_type` retained if later responses omit its repeated label.

## Remaining evidence boundary

The structured information-card and stats parsers are verified against official consumer code and fixtures; a current nonempty live notice/rules sample has not been accepted. `SuperTopicPage.notice` and `.rules` remain null when no explicitly labeled information card is supplied. No `pageInfo.notice`/`pageInfo.rules` key is guessed. `rawPageInfo` is retained. Missing fields do not grant a follow/check-in/publish capability. Detail summary followed/checked-in values remain unknown unless another verified service provides them. Followed list rows expose the actual returned `following` field.

Scoped tests cover detail metadata/channels, cursor termination, malformed/authentication responses, desktop search parameter encoding, source-selected discovery category, followed fixed/main rows and pagination, owner verification, card47 albums, cross-family server containers and safe link parsing.

## Native acceptance — 2026-11-22
Read-only `integration_test/supertopic_read_live_test.dart` passed on iPhone Air/iOS 27 and Android 10 with each installed app session preserved. Verified search, discovery, followed lists, mobile metadata/feed/continuation/selected filter and forced mobile-failure fallback against real desktop metadata/feed/continuation. Android also verified a returned desktop channel and fresh action-state preflight. No live social writes were made. Counts are recorded in the implementation plan, never assumed equal across devices/accounts. Native search returned `data[].page_id`, `st_url`, `st_scheme` without `scheme`; this variant now has a regression fixture.

Paging regression verification — 2026-11-26: 42 targeted tests and all 569 project tests passed; static analysis reported no issues. The current Codex browser inventory had no existing page; no live-device response is claimed for this report.
