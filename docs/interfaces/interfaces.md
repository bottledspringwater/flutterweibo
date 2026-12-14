# 微博客户端接口台账（v2）

> 由 `tool/interface_inventory.py` 自动从 `lib/` 源码、传输层白名单及真机只读体检证据生成；现行运行时规则与特殊兼容约定见 [live-contracts.md](live-contracts.md)。

## 一、汇总与覆盖统计

| 维度 | 统计 |
| --- | --- |
| 收录接口总数 | **162**（`m.weibo.cn`: 46 · `weibo.com`: 92 · `s.weibo.com`: 5 · `api.weibo.com`: 19） |
| 传输层白名单覆盖 | **162 / 162** 已列入 `WeiboTransport` / `WebImTransport` 白名单 |
| 最近真机实测通过（`pass` / `empty`） | **29** 个独立接口路径（实测日期：`2026-12-10`） |
| 体检样本总计（含多参数/空态对照） | 共 **47** 项：`pass` **38** · `empty` **6** · `fail` **1** · `skipped` **2**（`circuitBroken=False`） |

## 二、白名单与代码漂移核查

- **业务调用但未在标准静态白名单内（0 项）**：无
- **仅见于白名单/待核查（18 项）**：`api.weibo.com/webim/fileplatform/init.json`, `api.weibo.com/webim/groupchat/query.json`, `api.weibo.com/webim/groupchat/query_nick.json`, `api.weibo.com/webim/query_primary_info.json`, `api.weibo.com/webim/uploadx.json`, `s.weibo.com/pic`, `s.weibo.com/realtime`, `s.weibo.com/topic`, `s.weibo.com/video`, `weibo.com/ajax/config/get_config`, `weibo.com/ajax/favorites/tags/destroy_batch`, `weibo.com/ajax/favorites/tags/update`, `weibo.com/ajax/favorites/tags/update_batch`, `weibo.com/ajax/setting/deleteFilteredStatus`, `weibo.com/ajax/setting/deleteFilteredWords`, `weibo.com/ajax_proxy/chaohua/page/follow`, `weibo.com/ajax_proxy/chaohua/page/unfollow`, `weibo.com/ajax_proxy/chaohua/pcmain/objs`

## 三、按功能模块接口明细

### 会话与身份（4）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `m.weibo.cn` | `/api/config` | GET | 是 |  —  | account_session.dart, official_blocking.dart, post_actions.dart, post_detail_page.dart, post_visibility_actions.dart, session_page.dart, weibo_transport.dart | `pass` (mobileConfig: http=200, n=1, 1423ms) |
| `m.weibo.cn` | `/api/config/list` | GET | 是 |  —  | home_boards.dart, weibo_api.dart, weibo_transport.dart | `pass` (mobileConfigChannels: http=200, n=3, 260ms)<br>`pass` (mobileFollowGroups: http=200, n=3, 260ms) |
| `weibo.com` | `/ajax/config/get_config` | GET | 是 |  —  | weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/config` | GET | 是 | loginUid, type | account_library_api.dart, chat_attachment_loader.dart, desktop_feed_api.dart, home_boards.dart, main.dart, messages_api.dart, new_followers_api.dart, official_blocking.dart, official_preferences.dart, official_profile_settings.dart, post_actions.dart, post_pin_actions.dart, post_visibility_actions.dart, session_page.dart, subscriptions_api.dart, supertopic_actions.dart, supertopic_api.dart, weibo_notification_preferences.dart, weibo_official_filters.dart, weibo_official_settings.dart, weibo_transport.dart | `pass` (desktopUidConfig: http=200, n=1, 374ms)<br>`pass` (desktopEmojiCatalog: http=200, n=7488, 475ms) |

### 首页与关注流（12）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `m.weibo.cn` | `/api/container/getIndex` | GET | 是 | containerid, openApp, page, page_type, type, value | profile_api.dart, profile_sections.dart, search_api.dart, supertopic_api.dart, weibo_api.dart, weibo_transport.dart | `pass` (mobileRecommendedFeed: http=200, n=11, 840ms)<br>`pass` (mobileSelfProfile: http=200, n=3, 504ms)<br>`pass` (mobileUserProfile: http=200, n=4, 331ms)<br>`empty` (mobileCommonFollows: http=200, n=0)<br>`pass` (profileSectionPage: http=200, n=16, 793ms)<br>`pass` (searchPosts: http=200, n=15, 1187ms)<br>`pass` (searchRealtime: http=200, n=10, 771ms)<br>`pass` (searchImages: http=200, n=51, 1405ms)<br>`pass` (searchVideos: http=200, n=15, 1286ms)<br>`pass` (searchUsers: http=200, n=20, 485ms)<br>`pass` (searchSuperTopics: http=200, n=10, 402ms)<br>`skipped` (superTopicFeed: no_followed_supertopic) |
| `m.weibo.cn` | `/api/feed/trendtop` | GET | 是 |  —  | weibo_api.dart, weibo_transport.dart | `pass` (mobileHotFeed: http=200, n=20, 913ms) |
| `m.weibo.cn` | `/feed/circle` | GET | 是 |  —  | home_boards.dart, weibo_transport.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/feed/friends` | GET | 是 | max_id | weibo_api.dart, weibo_transport.dart | `pass` (mobileFollowingFeed: http=200, n=20, 466ms) |
| `m.weibo.cn` | `/feed/group` | GET | 是 |  —  | home_boards.dart, weibo_transport.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/feed/private` | GET | 是 |  —  | home_boards.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/feed/allGroups` | GET | 是 | fetch_hot, is_new_segment | home_boards.dart, weibo_transport.dart | `pass` (desktopFollowGroups: http=200, n=12, 316ms) |
| `weibo.com` | `/ajax/feed/friendstimeline` | GET | 是 |  —  | desktop_feed_api.dart, home_boards.dart, weibo_transport.dart | `pass` (desktopLatestFeed: http=200, n=25, 636ms) |
| `weibo.com` | `/ajax/feed/groupstimeline` | GET | 是 |  —  | home_boards.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/feed/menuback` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/feed/throwbatch` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/feed/unreadfriendstimeline` | GET | 是 |  —  | desktop_feed_api.dart, home_boards.dart, weibo_transport.dart | `pass` (desktopUnreadFollowingFeed: http=200, n=17, 1043ms) |

### 微博正文与互动（35）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `m.weibo.cn` | `/api/attitudes/create` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/attitudes/destroy` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/attitudes/show` | GET | 是 |  —  | post_detail_api.dart | `pass` (detailLikes: http=200, n=50, 469ms) |
| `m.weibo.cn` | `/api/comments/create` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/comments/reply` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/comments/show` | GET | 是 |  —  | post_detail_api.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/api/likes/destroy` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/likes/update` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/statuses/createfav` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/statuses/destroyfav` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/statuses/repost` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/statuses/repostTimeline` | GET | 是 |  —  | post_detail_api.dart | `pass` (reposts: http=200, n=4, 393ms)<br>`fail` (emptyRepostsControl: invalidResponse, code=0) |
| `m.weibo.cn` | `/api/statuses/update` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/statuses/uploadPic` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/comments/hotFlowChild` | GET | 是 |  —  | post_detail_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/comments/hotflow` | GET | 是 | id, max_id_type, mid | post_detail_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/statuses/extend` | GET | 是 | id | post_detail_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/statuses/show` | GET | 是 | id | messages_api.dart, post_actions.dart, post_detail_api.dart, post_pin_actions.dart, post_visibility_actions.dart, weibo_transport.dart | `pass` (mobilePostShow: http=200, n=1, 642ms) |
| `weibo.com` | `/ajax/favorites/all_fav` | GET | 是 |  —  | account_library_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/favorites/tags` | GET | 是 | is_show_total, page | account_library_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/favorites/tags/destroy_batch` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/favorites/tags/update` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/favorites/tags/update_batch` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/buildComments` | GET | 是 | count, fetch_level, id, is_mix, is_reload, is_show_bulletin, locale, uid | post_detail_api.dart, weibo_transport.dart | `pass` (hotComments: http=200, n=14, 773ms)<br>`pass` (timeComments: http=200, n=16, 1228ms)<br>`pass` (subReplies: http=200, n=1, 296ms)<br>`empty` (emptyTimeCommentsControl: http=200, n=0) |
| `weibo.com` | `/ajax/statuses/cancelTopStatus` | POST | 是 |  —  | post_pin_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/checkCanEdit` | GET | 是 | mid | post_actions.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/deleteFilters` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/editHistory` | GET | 是 | id | post_card.dart, post_detail_api.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/likelist` | GET | 是 |  —  | account_library_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/modify` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/modifyVisible` | POST | 是 |  —  | post_visibility_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/mymblog` | GET | 是 | feature, page, uid | post_pin_actions.dart, profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/setTopStatus` | POST | 是 |  —  | post_pin_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/show` | GET | 是 | id | post_detail_api.dart, post_pin_actions.dart, post_visibility_actions.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/update` | POST | 是 |  —  | post_visibility_actions.dart, supertopic_actions.dart, weibo_transport.dart | 写接口（手动专项） |

### 个人主页与关系（24）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `m.weibo.cn` | `/api/friendships/create` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/friendships/destory` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/users/show` | GET | 是 |  —  | post_actions.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/profile/delMyblog` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/friendships/friends` | GET | 是 | all, count, newFollowerCount, page, relate, type, uid | follow_groups.dart, new_followers_api.dart, profile_people_page.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/friendships/specialAdd` | POST | 是 |  —  | subscriptions_api.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/friendships/specialDestory` | POST | 是 |  —  | subscriptions_api.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/profile/detail` | GET | 是 | uid | profile_api.dart, weibo_transport.dart | `empty` (desktopProfileDetail: http=200, n=0) |
| `weibo.com` | `/ajax/profile/featuredetail` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/followContent` | GET | 是 | next_cursor, page, sortType | subscriptions_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getAlbumDetail` | GET | 是 | containerid | profile_section_view.dart, profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getAudioList` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getCollectionList` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getGroupMembers` | GET | 是 | list_id, page | follow_groups.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getGroups` | GET | 是 | showBilateral | follow_groups.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getImageWall` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getLikeList` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getSuperTopicInfo` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getVideoTab` | GET | 是 | uid | profile_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getWaterFallContent` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/getprofilevideolist` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/gettinyvideo` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/profile/info` | GET | 是 | uid | post_actions.dart, profile_api.dart, subscriptions_api.dart, weibo_transport.dart | `pass` (desktopUserProfile: http=200, n=6, 263ms) |
| `weibo.com` | `/ajax/profile/myhot` | GET | 是 |  —  | profile_sections.dart, weibo_transport.dart | 未自动探针（只读） |

### 搜索与热搜（19）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `m.weibo.cn` | `/api/search/atusers` | GET | 是 |  —  | composer_entity_picker.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/api/search/suggest` | GET | 是 | keyword | search_api.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/api/suggest/shotspot` | GET | 是 |  —  | composer_entity_picker.dart | 未自动探针（只读） |
| `s.weibo.com` | `/pic` | GET | 是 |  —  | 仅白名单 | 未自动探针（只读） |
| `s.weibo.com` | `/realtime` | GET | 是 |  —  | 仅白名单 | 未自动探针（只读） |
| `s.weibo.com` | `/topic` | GET | 是 |  —  | 仅白名单 | 未自动探针（只读） |
| `s.weibo.com` | `/video` | GET | 是 |  —  | 仅白名单 | 未自动探针（只读） |
| `s.weibo.com` | `/weibo` | GET | 是 |  —  | search_api.dart | `pass` (searchHtmlSWeibo: http=200, n=1, 1499ms) |
| `weibo.com` | `/ajax/profile/searchblog` | GET | 是 |  —  | search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/side/hotSearch` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | `pass` (desktopHotSearch: http=200, n=52, 307ms) |
| `weibo.com` | `/ajax/side/search` | GET | 是 | q | search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/acg` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/entertainment` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/life` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/search` | GET | 是 |  —  | main.dart, search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/searchProfile` | GET | 是 |  —  | search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/social` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/sport` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/statuses/technology` | GET | 是 |  —  | hot_search_api.dart, weibo_transport.dart | 未自动探针（只读） |

### 超话社区（9）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `weibo.com` | `/ajax/profile/topicContent` | GET | 是 | page, tabid | supertopic_api.dart, weibo_transport.dart | `empty` (followedSuperTopics: http=200, n=0) |
| `weibo.com` | `/ajax/stopic/cates` | GET | 是 |  —  | supertopic_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/stopic/list` | GET | 是 | keyword, page, sort_id | supertopic_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax_proxy/chaohua/page` | GET | 是 | flowId, lcardid | supertopic_actions.dart, supertopic_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax_proxy/chaohua/page/checkin` | POST | 是 |  —  | supertopic_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax_proxy/chaohua/page/extend` | GET | 是 | page_id, show_recommend | supertopic_actions.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax_proxy/chaohua/page/follow` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax_proxy/chaohua/page/unfollow` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax_proxy/chaohua/pcmain/objs` | GET | 是 |  —  | weibo_transport.dart | 未自动探针（只读） |

### 消息通知（19）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `m.weibo.cn` | `/api/chat/list` | GET | 是 |  —  | chat_api.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/api/chat/send` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/chat/upload` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/groupchat/list` | GET | 是 |  —  | chat_api.dart | 未自动探针（只读） |
| `m.weibo.cn` | `/api/groupchat/send` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `m.weibo.cn` | `/api/remind/unread` | GET | 是 | t | notification_unread_reader.dart, unread_counts.dart | `pass` (remindUnread: http=200, n=1, 296ms) |
| `m.weibo.cn` | `/message/attitude` | GET | 是 | page | messages_api.dart, weibo_transport.dart | `pass` (inboxLikes: http=200, n=20, 926ms) |
| `m.weibo.cn` | `/message/cmt` | GET | 是 | page | messages_api.dart, weibo_transport.dart | `pass` (inboxCommentsReceived: http=200, n=3, 520ms) |
| `m.weibo.cn` | `/message/mentionsAt` | GET | 是 | page | messages_api.dart, weibo_transport.dart | `pass` (inboxMentionsPosts: http=200, n=1, 438ms) |
| `m.weibo.cn` | `/message/mentionsCmt` | GET | 是 | page | messages_api.dart, weibo_transport.dart | `empty` (inboxMentionsComments: http=200, n=0) |
| `m.weibo.cn` | `/message/msglist` | GET | 是 | page | chat_api.dart, main.dart, notification_unread_reader.dart, weibo_transport.dart | `pass` (chatMsgList: http=200, n=4, 415ms) |
| `m.weibo.cn` | `/message/myCmt` | GET | 是 |  —  | messages_api.dart, weibo_transport.dart | `empty` (inboxCommentsSent: http=200, n=0) |
| `m.weibo.cn` | `/message/notelist` | GET | 是 |  —  | chat_api.dart, weibo_transport.dart | `pass` (chatNoteList: http=200, n=1, 370ms) |
| `weibo.com` | `/ajax/comments/mentions` | GET | 是 |  —  | messages_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/message/attitudes` | GET | 是 |  —  | messages_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/message/cmt` | GET | 是 |  —  | messages_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/message/myCmt` | GET | 是 |  —  | messages_api.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/message/remind` | GET, POST | 是 |  —  | messages_api.dart, weibo_transport.dart | `pass` (notificationPreferences: http=200, n=1, 267ms) |
| `weibo.com` | `/ajax/statuses/mentions` | GET | 是 |  —  | messages_api.dart, weibo_transport.dart | 未自动探针（只读） |

### 私信与 WebIM 群聊（19）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `api.weibo.com` | `/webim/2/direct_messages/messageboxsearch.json` | GET | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/2/direct_messages/new.json` | POST | 是 |  —  | main.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/fileplatform/init.json` | POST | 是 |  —  | webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/add_admin.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/create.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/delete_admin.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/exit.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/is_members.json` | GET | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/groupchat/join.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/kick.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/query.json` | GET | 是 |  —  | webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/groupchat/query_message.json` | GET | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/groupchat/query_nick.json` | GET | 是 |  —  | webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/groupchat/send_message.json` | POST | 是 |  —  | main.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/groupchat/update.json` | POST | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 写接口（手动专项） |
| `api.weibo.com` | `/webim/query_bilateral_friends.json` | GET | 是 |  —  | chat_remote_api.dart, webim_transport.dart | `pass` (webimBilateralFriends: http=200, n=1, 800ms) |
| `api.weibo.com` | `/webim/query_group.json` | GET | 是 |  —  | chat_remote_api.dart, webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/query_primary_info.json` | GET | 是 |  —  | webim_transport.dart | 未自动探针（只读） |
| `api.weibo.com` | `/webim/uploadx.json` | POST | 是 | is_chunk, source | webim_transport.dart | 写接口（手动专项） |

### 直播与媒体（2）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `weibo.com` | `/l/!/2/wblive/room/show_pc_live.json` | GET | 是 | live_id | weibo_live_api.dart, weibo_transport.dart | `skipped` (liveRoom: no_live_post_in_feed_sample) |
| `weibo.com` | `/l/pc/anchor/live` | GET | 是 | live_id | feed_data.dart, weibo_live_api.dart, weibo_transport.dart | 未自动探针（只读） |

### 官方设置与过滤（19）

| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |
| --- | --- | --- | --- | --- | --- | --- |
| `weibo.com` | `/ajax/setting/checkNickNameVaild` | GET | 是 |  —  | official_profile_settings.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/deleteFilteredStatus` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/setting/deleteFilteredUser` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/setting/deleteFilteredWords` | POST | 是 |  —  | weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/setting/getBasicInfo` | GET | 是 |  —  | official_profile_settings.dart, weibo_official_settings.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/getFilteredAssistant` | GET | 是 |  —  | weibo_official_filters.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/getFilteredStatus` | GET | 是 |  —  | weibo_official_filters.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/getFilteredUsers` | GET | 是 | page | post_actions.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/getFilteredWords` | GET | 是 |  —  | weibo_official_filters.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/getPrivacy` | GET | 是 |  —  | official_preferences.dart, weibo_official_settings.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/getSettings` | GET | 是 |  —  | weibo_notification_preferences.dart, weibo_transport.dart | `pass` (officialPreferences: http=200, n=1, 347ms) |
| `weibo.com` | `/ajax/setting/getWatermark` | GET | 是 |  —  | official_preferences.dart, weibo_official_settings.dart, weibo_transport.dart | 未自动探针（只读） |
| `weibo.com` | `/ajax/setting/updateBlockWords` | POST | 是 |  —  | official_blocking.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/setting/updateNickNameVaild` | POST | 是 |  —  | official_profile_settings.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/setting/updateProfileBasic` | POST | 是 |  —  | official_profile_settings.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/setting/updateProfileExtend` | POST | 是 |  —  | official_profile_settings.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/filterUser` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/filterWeibo` | POST | 是 |  —  | official_blocking.dart, weibo_transport.dart | 写接口（手动专项） |
| `weibo.com` | `/ajax/statuses/negativesUpdate` | POST | 是 |  —  | post_actions.dart, weibo_transport.dart | 写接口（手动专项） |
