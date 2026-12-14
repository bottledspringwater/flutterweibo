# 微博已登录网页：逐功能实际请求抓取

采集日期：2026-10-08。使用 Brave 中已有的登录会话，通过真实页面点击、搜索、标签切换和滚动观察请求。没有用猜测路径的批量请求代替网页证据，也没有重新登录或清空真实 Cookie。

**本轮主要只读网页功能抓取已完成。** 以下数量按 `host + path` 去重，包含页面配置与辅助请求；不是可实现功能数量，也不是所有微博接口的总数。

| 证据等级 | 路径数 | 本轮保留记录 |
|---|---:|---:|
| 实际读取并解析 JSON 的 GET 请求 | 63 | 205 |
| 实际打开的桌面搜索 HTML 页面 | 6 | 6 |
| 只有请求元数据，未导出响应内容 | 11 | 元数据共 32 条，其中部分与 JSON 请求重合 |
| 观察到的不同站点路径合计 | 80 | 各证据等级不重复计数 |

JSON 表中的请求均观察到 HTTP 200。除一条经网页确认的空转发响应 `ok=0` 外，业务标志为 `ok=1` 或接口没有该字段。没有业务标志时，只能称为收到 JSON，不能自行推断权限或内容完整性。

## 核心功能与 JSON 路径

参数列是本轮观察到的参数名并集，部分只出现在后续分页或特定变体中。响应结构是样本字段，不是完整 schema。数组列仅列集合路径，原始批次长度保留在 JSON，不能当作总数、未读数或界面行数。

### weibo.com

| 页面用途 | 实际路径 | 观察到的参数名 | 响应集合／资料字段 | 分页／数量字段 |
|---|---|---|---|---|
| @我的评论 | `/ajax/comments/mentions` | — | `data.comments`、`data.miss_ids`、`data.report_data.classes` | `data.next_cursor`、`data.previous_cursor`、`data.total_number` |
| 桌面网页配置 | `/ajax/config/get_config` | — | — | — |
| 收藏微博 | `/ajax/favorites/all_fav` | `page`、`with_total` | `data.status` | `data.total_number`、`total_page` |
| 收藏标签 | `/ajax/favorites/tags` | `is_show_total`、`page` | `tags` | `total_number` |
| 首页分组配置 | `/ajax/feed/allGroups` | — | `groups` | `total_number` |
| 最新微博信息流 | `/ajax/feed/friendstimeline` | `count`、`fid`、`list_id`、`max_id`、`refresh`、`since_id` | `statuses`、`statuses[].attitudes_count`、`statuses[].comments_count`、`statuses[].isLongText`、`statuses[].reposts_count` | `max_id`、`max_id_str`、`since_id`、`since_id_str`、`total_number` |
| 特别关注／好友圈／悄悄关注信息流 | `/ajax/feed/groupstimeline` | `count`、`fast_refresh`、`list_id`、`refresh` | `statuses`、`statuses[].attitudes_count`、`statuses[].comments_count`、`statuses[].isLongText`、`statuses[].reposts_count` | `max_id`、`max_id_str`、`since_id`、`since_id_str`、`total_number` |
| 推荐／热门榜单信息流 | `/ajax/feed/hottimeline` | `containerid`、`count`、`extparam`、`group_id`、`max_id`、`refresh`、`since_id` | `statuses`、`statuses[].attitudes_count`、`statuses[].comments_count`、`statuses[].isLongText`、`statuses[].reposts_count` | `max_id`、`since_id`、`total_number` |
| 全部关注信息流 | `/ajax/feed/unreadfriendstimeline` | `count`、`list_id`、`refresh`、`since_id` | `statuses`、`statuses[].attitudes_count`、`statuses[].comments_count`、`statuses[].isLongText`、`statuses[].reposts_count` | `max_id`、`max_id_str`、`since_id`、`since_id_str` |
| 关注／粉丝列表变体（用途由参数与页面决定） | `/ajax/friendships/friends` | `count`、`fansSortType`、`newFollowerCount`、`page`、`relate`、`type`、`uid` | `followers_count`、`new_follows.list`、`users`、`users[].followers_count`、`users[].friends_count`、`users[].screen_name`、`users[].statuses_count` | `next_cursor`、`next_page`、`previous_cursor`、`total_number` |
| 收到的点赞通知 | `/ajax/message/attitudes` | — | `data.attitudes`、`data.miss_ids`、`data.report_data.classes` | `data.next_cursor`、`data.previous_cursor`、`data.total_number` |
| 收到的评论通知 | `/ajax/message/cmt` | — | `data.comments`、`data.miss_ids`、`data.report_data.classes` | `data.next_cursor`、`data.previous_cursor`、`data.total_number` |
| 发出的评论 | `/ajax/message/myCmt` | — | `data.comments` | `data.next_cursor`、`data.next_cursor_str`、`data.previous_cursor`、`data.previous_cursor_str`、`data.total_number` |
| 未读提示 | `/ajax/message/unreadHint` | `group_ids` | `data.apps`、`data.groups` | — |
| 个人主页详细资料 | `/ajax/profile/detail` | `uid` | `data.label_desc` | — |
| 关注用户列表 | `/ajax/profile/followContent` | `next_cursor`、`page`、`sortType` | `data.follows.users`、`data.specialAttention.users` | `data.follows.next_cursor`、`data.follows.previous_cursor`、`data.follows.total_number`、`data.total_number` |
| 关注分组成员 | `/ajax/profile/getGroupMembers` | `list_id`、`page` | `data.users` | `data.total_number` |
| 关注分组 | `/ajax/profile/getGroups` | `showBilateral` | `data.lists` | `data.total_number` |
| 个人页列表开关配置 | `/ajax/profile/getSwitch` | `type` | — | — |
| 个人主页资料（昵称、粉丝、关注、微博数） | `/ajax/profile/info` | `scene`、`uid` | `data.tabList`、`data.user.followers_count`、`data.user.friends_count`、`data.user.screen_name`、`data.user.statuses_count` | — |
| 个人主页附加资料 | `/ajax/profile/sidedetail` | `uid` | `data.fansgroup.affiliated_groups`、`data.service` | `data.fansgroup.total` |
| 个人页列表标签配置 | `/ajax/profile/tablist` | — | `data.list` | — |
| 经常访问页的卡片容器 | `/ajax/profile/topicContent` | `tabid` | `data.data` | — |
| 热搜 | `/ajax/side/hotSearch` | — | `data.hotgovs`、`data.realtime` | — |
| 帖子评论、排序及评论回复展开 | `/ajax/statuses/buildComments` | `count`、`fetch_level`、`flow`、`id`、`is_mix`、`is_reload`、`is_show_bulletin`、`locale`、`max_id`、`type`、`uid` | `data`、`filter_group`、`rootComment` | `max_id`、`total_number` |
| 长正文扩展 | `/ajax/statuses/extend` | `id` | `annotations`、`attitudes_count`、`comments_count`、`multi_attitude`、`reposts_count`、`voice.voice_tags` | — |
| 我赞过的微博（不是点赞通知） | `/ajax/statuses/likelist` | `page`、`uid`、`with_total` | `data.list` | — |
| @我的微博（不是独立转发通知） | `/ajax/statuses/mentions` | — | `data.ad_version_2_weibo`、`data.miss_ids`、`data.report_data.classes`、`data.statuses` | `data.next_cursor`、`data.previous_cursor`、`data.total_number` |
| 个人主页微博列表 | `/ajax/statuses/mymblog` | `feature`、`page`、`uid` | `data.list`、`data.topicList` | `data.since_id`、`data.total` |
| 帖子转发列表 | `/ajax/statuses/repostTimeline` | `count`、`id`、`moduleID`、`page` | `data`、`data[].attitudes_count`、`data[].comments_count`、`data[].isLongText`、`data[].reposts_count` | `max_page`、`next_cursor`、`total_number` |
| 帖子详情 | `/ajax/statuses/show` | `id`、`isGetLongText`、`locale` | `annotations`、`attitudes_count`、`comments_count`、`isLongText`、`pic_ids`、`reposts_count`、`user.icon_list`、`user.screen_name` | — |

### m.weibo.cn

| 页面用途 | 实际路径 | 观察到的参数名 | 响应集合／资料字段 | 分页／数量字段 |
|---|---|---|---|---|
| 帖子点赞用户列表（不是点赞操作） | `/api/attitudes/show` | `id`、`page` | `data.data` | `data.total_number` |
| 移动网页配置 | `/api/config` | — | — | — |
| 多功能卡片容器（变体见下表） | `/api/container/getIndex` | `containerid`、`launchid`、`lfid`、`luicode`、`openApp`、`page`、`page_type`、`type`、`value` | `data.cardlistInfo.cardlist_head_cards`、`data.cardlistInfo.cardlist_menus`、`data.cardlistInfo.filter_group`、`data.cardlistInfo.more_btns`、`data.cardlistInfo.toolbar_menus`、`data.cards` | `data.cardlistInfo.since_id`、`data.cardlistInfo.total` |
| 热门榜单信息流 | `/api/feed/trendtop` | `containerid` | `data.ad`、`data.statuses` | `data.max_id`、`data.total_number` |
| 未读提示 | `/api/remind/unread` | `t` | — | — |
| 帖子转发列表 | `/api/statuses/repostTimeline` | `id`、`page` | `data.data` | `data.total_number` |
| 帖子评论列表 | `/comments/hotflow` | `id`、`max_id`、`max_id_type`、`mid` | `data.data` | `data.max_id`、`data.max_id_type`、`data.total_number` |
| 好友圈信息流 | `/feed/circle` | — | `data.ad`、`data.advertises`、`data.statuses` | `data.max_id`、`data.max_id_str`、`data.next_cursor`、`data.next_cursor_str`、`data.previous_cursor`、`data.previous_cursor_str`、`data.since_id`、`data.since_id_str`、`data.total_number` |
| 关注信息流 | `/feed/friends` | — | `data.ad`、`data.advertises`、`data.statuses` | `data.max_id`、`data.max_id_str`、`data.next_cursor`、`data.next_cursor_str`、`data.previous_cursor`、`data.previous_cursor_str`、`data.since_id`、`data.since_id_str`、`data.total_number` |
| 特别关注分组信息流 | `/feed/group` | `gid` | `data.ad`、`data.advertises`、`data.statuses` | `data.max_id`、`data.max_id_str`、`data.next_cursor`、`data.next_cursor_str`、`data.previous_cursor`、`data.previous_cursor_str`、`data.since_id`、`data.since_id_str`、`data.total_number` |
| 悄悄关注信息流 | `/feed/private` | — | — | `data.max_id`、`data.next_cursor`、`data.next_cursor_str`、`data.previous_cursor`、`data.previous_cursor_str`、`data.total_number` |
| 收到的点赞通知 | `/message/attitude` | `page` | `data` | — |
| 收到的评论通知 | `/message/cmt` | `page` | `data` | — |
| @我的微博（不是独立转发通知） | `/message/mentionsAt` | `page` | `data`、`data[].attitudes_count`、`data[].comments_count`、`data[].isLongText`、`data[].reposts_count` | — |
| @我的评论 | `/message/mentionsCmt` | `page` | `data` | — |
| 私信会话列表 | `/message/msglist` | `page` | `data` | — |
| 发出的评论 | `/message/myCmt` | `page` | `data` | — |
| 未关注人私信列表 | `/message/notelist` | `page` | `data.data` | `data.total_number` |
| 个人主页资料及微博列表 | `/profile/info` | `uid` | `data.statuses`、`data.user.follow_count`、`data.user.followers_count`、`data.user.screen_name`、`data.user.statuses_count` | — |

### api.weibo.com

| 页面用途 | 实际路径 | 观察到的参数名 | 响应集合／资料字段 | 分页／数量字段 |
|---|---|---|---|---|
| 私信联系人／会话搜索 | `/webim/2/direct_messages/messageboxsearch.json` | `key`、`pagecount`、`source`、`t`、`types` | `contacts.total_num`、`groups.total_num` | — |
| 私信页用户资料 | `/webim/2/users/show.json` | `source`、`t`、`uid` | `screen_name` | — |

## 移动版容器接口的功能变体

以下功能实际触发了 `/api/container/getIndex`。相同路径对应不同容器和搜索条件，因此不能用接口路径数衡量功能数。容器中的卡片还可能包含广告、推荐、说明或嵌套列表。

| 已操作的页面／标签 | 参数名 | 保存的请求证据 ID |
|---|---|---|
| 收藏微博 | `containerid`、`openApp` | `mobile:29` |
| 粉丝页（推荐区与实际粉丝在同页） | `containerid` | `mobile:65` |
| 首页返回时的容器刷新（具体用途未单独确认） | `containerid`、`openApp` | `mobile:17` |
| 关注用户列表 | `containerid` | `mobile:62` |
| 经常访问 | `containerid` | `mobile:63` |
| 我赞过的微博 | `containerid`、`openApp` | `mobile:30` |
| 个人主页相册 | `containerid`、`launchid`、`lfid`、`luicode`、`type`、`value` | `mobile:2` |
| 个人主页视频 | `containerid`、`launchid`、`lfid`、`luicode`、`type`、`value` | `mobile:1` |
| 热门推荐 | `containerid`、`openApp` | `mobile:7` |
| 综合搜索 | `containerid`、`page_type` | `mobile:47` |
| 评论搜索 | `containerid`、`page_type` | `mobile:55` |
| 搜索入口／热搜建议 | `containerid`、`page_type` | `mobile:46` |
| 关注范围搜索 | `containerid`、`page_type` | `mobile:53` |
| 热门搜索 | `containerid`、`page_type` | `mobile:54` |
| 图片搜索 | `containerid`、`page_type` | `mobile:51` |
| 地点搜索 | `containerid`、`page`、`page_type` | `mobile:58`、`mobile:59` |
| 商品搜索 | `containerid`、`page_type` | `mobile:60` |
| 实时搜索 | `containerid`、`page_type` | `mobile:49` |
| 超话搜索 | `containerid`、`page_type` | `mobile:57` |
| 话题搜索 | `containerid`、`page_type` | `mobile:56` |
| 用户搜索 | `containerid`、`page_type` | `mobile:50` |
| 视频搜索 | `containerid`、`page_type` | `mobile:52` |

## 实际触发的分页和排序

下面仅列本轮真实点击或滚动产生的后续请求；返回游标字段本身不算已验证下一页。ID 用于定位 JSON 中的原始记录，保留的页码不含账号或帖子标识。

| 页面功能 | 实际参数变化／操作 | 证据 |
|---|---|---|
| 桌面关注用户列表 | 首次请求后，滚动请求出现 `next_cursor`、`page` | `desktop:20`、`desktop:21` |
| 桌面最新微博 | 滚动后出现 `max_id`，首批带 `since_id` | `desktop:84`、`desktop:88` |
| 桌面帖子评论 | 切换按时间排序出现 `flow`，后续批次出现 `max_id` | `desktop:178`、`desktop:180` |
| 桌面评论回复 | 点击展开回复，`is_mix=1`，带 `max_id` | `desktop:191`、`desktop:193` |
| 桌面帖子转发 | 实际观察到 `page=1/2/3` | `desktop:187`、`desktop:188`、`desktop:189` |
| 移动版评论通知 | 实际观察到 `page=1/2` | `mobile:33`、`mobile:34` |
| 移动版帖子评论 | 初次请求无 `max_id`；滚动后带 `max_id`、`max_id_type` | `mobile:5`、`mobile:72`、`mobile:73` |
| 移动版帖子转发 | 非空样本实际观察到 `page=1/2` | `mobile:74`、`mobile:75` |
| 移动版帖子点赞用户 | 非空样本实际观察到 `page=1/2` | `mobile:76`、`mobile:77` |

## 桌面搜索：HTML 页面入口

这六项是实际点击打开、观察到 HTTP 200 的文档导航。尚未把这些 HTML 页面转换成 JSON API。

| 筛选 | 主机 | 路径 | 参数名 | 响应 |
|---|---|---|---|---|
| 综合 | `s.weibo.com` | `/weibo` | `q` | HTML，HTTP 200 |
| 用户 | `s.weibo.com` | `/user` | `Refer`、`q` | HTML，HTTP 200 |
| 实时 | `s.weibo.com` | `/realtime` | `Refer`、`q`、`rd`、`tw` | HTML，HTTP 200 |
| 视频 | `s.weibo.com` | `/video` | `Refer`、`hasvideo`、`q`、`tw`、`xsort` | HTML，HTTP 200 |
| 图片 | `s.weibo.com` | `/pic` | `Refer`、`q` | HTML，HTTP 200 |
| 话题 | `s.weibo.com` | `/topic` | `Refer`、`pagetype`、`q`、`topic` | HTML，HTTP 200 |

## 仅观察到请求元数据的路径

私信首页成功显示已有会话。下列路径来自该页资源请求记录；HTTP 状态可见，但没有导出 JSON 内容、请求体或方法，不能冒充完整验证。私信联系人搜索和用户资料的 JSON 证据已在前面的 `api.weibo.com` 表中单列。`push_settings.json` 的出现也不能证明能够复用官方原生推送。

| 主机 | 实际路径 | 观察到的参数名 | HTTP 状态 |
|---|---|---|---|
| `api.weibo.com` | `/webim/2/direct_messages/contacts.json` | `add_virtual_user`、`count`、`is_include_folder`、`is_include_group`、`need_back`、`source`、`special_source`、`t` | 200 |
| `api.weibo.com` | `/webim/2/direct_messages/get_settings.json` | `source`、`t`、`type` | 200 |
| `api.weibo.com` | `/webim/2/direct_messages/public/block_query.json` | `source`、`t` | 200 |
| `api.weibo.com` | `/webim/2/direct_messages/public/query_remind_type.json` | `source`、`t` | 200 |
| `api.weibo.com` | `/webim/2/notice_center/outer/push_settings.json` | `source`、`t`、`ua` | 200 |
| `api.weibo.com` | `/webim/emotions.json` | `source`、`t` | 200 |
| `api.weibo.com` | `/webim/groupchat/query_fangroup_ability.json` | `source`、`t` | 200 |
| `api.weibo.com` | `/webim/query_config.json` | `source`、`t` | 200 |
| `api.weibo.com` | `/webim/query_primary_info.json` | `source`、`t` | 200 |
| `api.weibo.com` | `/webim/query_remark.json` | `source`、`t` | 200 |
| `m.weibo.cn` | `/api/config/list` | — | 200 |

## 辅助 JSON 请求

以下为网页附加配置、推荐侧栏、广告或其他辅助读取，不算独立核心产品功能。

| 主机 | 实际路径 | 参数名 | 响应集合 |
|---|---|---|---|
| `weibo.com` | `/ajax/feed/getTipsAd` | `page`、`posid` | `data` |
| `weibo.com` | `/ajax/friendships/fanslistRecom` | — | `list`、`list[].followers_count`、`list[].friends_count`、`list[].screen_name` |
| `weibo.com` | `/ajax/side/bandUnified` | `last_tab`、`last_tab_time`、`type` | `data.hotgovs`、`data.realtime`、`tabs` |
| `weibo.com` | `/ajax/side/cards` | `from`、`id` | `data` |
| `weibo.com` | `/ajax/side/cards/sideBusiness` | — | `data` |
| `weibo.com` | `/ajax/side/cards/sideInterested` | `count` | `data.users` |
| `weibo.com` | `/ajax/side/cards/sideUser` | `id`、`idType` | `data.user.followers_count`、`data.user.friends_count`、`data.user.screen_name`、`data.user.statuses_count` |
| `weibo.com` | `/ajax/side/search` | `q` | `data.history`、`data.hotquery`、`data.query_relates`、`data.real_hot`、`data.user`、`data.users` |
| `weibo.com` | `/ajax/statuses/checkAllowCommentWithPic` | `id` | — |
| `weibo.com` | `/ajax/statuses/checkReward` | `mid`、`reward_scheme`、`type`、`uid` | `data.user.followers_count`、`data.user.friends_count`、`data.user.screen_name`、`data.user.statuses_count` |
| `m.weibo.cn` | `/friendships/groups` | `extparams`、`uid` | `data.listed.lists`、`data.lists` |

## 空结果、未覆盖项与接入边界

- 小样本帖的转发列表：`mobile:3` 返回 `ok=0`，网页显示“还没有人转发过”；另一个非空帖子在相同路径返回 `ok=1` 并成功分页。保留原始业务标志，同时记录网页空状态。
- 桌面悄悄关注、收藏标签等空集合不自动等同接口失效。真实空列表与无有效响应应分开处理。
- 消息箱未观察到独立转发通知入口。`statuses/mentions`、`message/mentionsAt` 是 @我的微博，不能当作转发通知；帖子转发列表也不是收到转发消息。
- 桌面帖子详情未找到独立的只读点赞用户列表入口；已验证移动版的 `/api/attitudes/show`。没有点击写入点赞按钮代替列表验证。
- 移动版关注菜单未观察到“最新微博”独立选项；本轮最新微博分页证据来自桌面端。
- 私信会话内容与实时消息通道没有展开验证；本轮只查看会话列表与联系人搜索，没有发送消息。
- 哪端能取得有效数据就使用哪端。此报告不建立固定移动／桌面优先级，也不把真实空列表强行换端解释成失败。
- 搜索十二种移动标签实际请求均返回 JSON，但 `ok=1` 不保证某个关键词一定有结果。网页用途和嵌套卡片仍需客户端解析。
- 这是浏览器已有会话的网页证据，尚不能代替 Flutter 端的 Cookie、请求头、权限和分页集成回归。

## 采集方法与审计

- 临时观察器记录网页自身的 fetch／XHR，不额外批量探测接口。完整导航的初始请求在部分页面只能保留资源元数据；这些证据分开标注。
- 保存主机、路径、方法、参数名、少量白名单筛选／页码、HTTP 状态、业务标志与结构类型。没有保存 Cookie、Token 值、账号／帖子 ID、消息正文或密码。字段名如 `user_token` 仅用于描述 schema。
- 结构采样最多三层，每个对象前 30 个字段，每个数组首个元素；字段缺失不能据此断言接口没有该字段。
- 阶段标签用于定位采集过程；网页后台或侧栏请求可能出现在另一个阶段，不能只靠标签推断请求用途。
- 统计日志已排除；没有进行发帖、评论、转发、点赞或发送私信的写入测试。
- 一次导航误匹配触发了关注；已立即在对应用户主页取消关注。创建和撤销接口均返回 HTTP 200、`ok=1`，页面恢复“关注”按钮。两条写入从只读清单剔除，在 JSON 的 `excluded_write_events` 独立保留审计，不计入验证数量。
- 桌面、私信和移动版临时观察器均已停止；移动版临时记录存储已移除。真实登录状态未清理。

## 文件

- 汇总 JSON：[page-capture-2026-10-08.json](page-capture-2026-10-08.json)。
- 桌面原始脱敏证据：[weibo-desktop-page-capture-final-2026-10-08.json](weibo-desktop-page-capture-final-2026-10-08.json)。
- 移动原始脱敏证据：[weibo-mobile-page-capture-2026-10-08.json](weibo-mobile-page-capture-2026-10-08.json)。
- 私信原始脱敏证据：[weibo-private-page-capture-2026-10-08.json](weibo-private-page-capture-2026-10-08.json)。
- 前一轮直接请求接口的测试（独立证据）：[authenticated-2026-10-08.md](authenticated-2026-10-08.md)。
