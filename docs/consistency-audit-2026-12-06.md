# FlutterWeibo 全盘体验与代码一致性体检报告

> 审计范围：`lib/` 全量 235 个 Dart 文件（4 路并行只读审计，全部问题均附精确源码行号，未改动任何业务代码）。
> 结论：**无 P0 级跨账号数据泄漏或崩溃漏洞**，但存在 **17 项高感知 P1 体验割裂** 与 **20+ 项 P2 级组件/样式/状态漂移**。

---

## 一、核心体验割裂清单（P1 — 用户最直接感受到的“不一致”）

### 1. 帖子状态不同步（卡片 vs 详情 vs 列表）
- **赞/藏/转/评不同步**：卡片（[post_card.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/post_card.dart#L248-L342)）和详情页（[post_detail_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_page.dart#L364-L446)）各自维护本地状态，在详情页点赞、取消收藏、评论、转发后返回列表，列表卡片仍是旧状态；在「我赞过的 / 收藏」里取消后条目仍留在原位。
- **删帖与编辑不刷新列表**：在详情页删除或编辑自己的微博后，已挂载的首页、搜索、个人主页列表仍显示旧内容（[post_detail_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_page.dart#L596)）。
- **关注/拉黑不同步**：在个人主页关注/取关/拉黑后，返回分组列表或时间线不会联动更新（[profile_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_page.dart#L1025-L1121)）。
- **写操作权限判断不一致**：游客或会话恢复期间，列表卡片上的赞/转/评看起来可点，点完才报错；合并转发原帖和详情页对收藏/点赞/转发权限的校验口径不统一（[post_card.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/post_card.dart#L370)、[grouped_repost_card.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/grouped_repost_card.dart#L163)、[post_detail_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_page.dart#L419)）。

### 2. 导航、刷新与分页行为割裂
- **双击底栏刷新目标错位**：在「消息」和「我的」页双击底栏图标时，触发的不是刷新当前消息分类或个人资料，而是整套会话重检（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L699-L761)、[main.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/main.dart#L3078)）。
- **分页策略两极分化**：
  - 搜索、私信会话、分组成员、关注/粉丝列表、订阅管理、非持久化时间线在遇到“重叠页/整页被过滤为空”时会**提前误判已到底部**（[search_controller.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/search/search_controller.dart#L183-L198)、[feed_controller.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/feed_controller.dart#L204)）。
  - 持久化时间线与帖子一级评论只比对上一个游标，遇到 `A → B → A` 游标回环时可能持续请求（[feed_controller.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/feed_controller.dart#L163-L211)、[post_detail_api.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_api.dart#L303)）。
  - 聊天内搜索在翻到一页无匹配旧消息后，自动翻页会卡住（[chat_pages.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_pages.dart#L863-L888)）。
- **刷新失败/修订破坏正在看的内容**：订阅流刷新前先清空已展示内容，失败时原本的帖子直接没了；离线库任意修订或重试都会重置回前 20 条（[subscription_feed.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/subscription_feed.dart#L59-L73)、[offline_library_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/offline_library_page.dart#L101-L130)）。
- **登录失效恢复路径不统一**：搜索与账号库在失效时提供「去登录」按钮，但帖子详情、关注分组、超话、订阅和私信在会话过期后往往只给「重试」甚至提示检查网络（[post_detail_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_page.dart#L309-L348)、[follow_groups.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/follow_groups.dart#L223)、[super_topics_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/supertopics/super_topics_page.dart#L245)）。

### 3. 头像/用户名跳转缺口
- 群聊气泡发送者头像/昵称不可点（模型与缓存丢弃了 sender UID）；私信顶部对方标题不可点；群成员页、订阅管理行、屏蔽用户行、通知里的被引用作者也缺少头像/昵称直达主页（[chat_api.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_api.dart#L28-L64)、[chat_pages.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_pages.dart#L1299-L1486)、[messages_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/messages_page.dart#L582-L612)）。

### 4. 英文界面下的中英混杂与原始报错透出
- **硬编码中文直接出现在英文 iPhone 上**：
  - 初次启动欢迎页全页中文（[welcome_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/onboarding/welcome_page.dart#L143-L214)）。
  - 设置中的「底栏当前图标点击 / 单击回顶，双击刷新 / 仅双击回顶」（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L1224-L1227)）。
  - 多处模型兜底字面量直接进 UI：`微博用户`、`微博视频`、`查看图片`、`微`、`群聊`、`此消息类型暂不支持显示`（[feed_data.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/feed_data.dart#L461-L860)、[chat_api.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_api.dart#L162)、[post_card.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/post_card.dart#L868)）。
  - 官方设置/资料/屏蔽页存在大量内联双语分支而非走 ARB（[official_profile_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/settings/official_profile_page.dart)、[official_blocking_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/settings/official_blocking_page.dart)、[official_preferences_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/settings/official_preferences_page.dart)）。
- **微博原始中文错误直接透出到英文界面**：帖子详情、编辑、置顶、超话、修改资料直接展示服务端原始 `msg`（[post_detail_api.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_api.dart#L80)、[post_actions.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_actions.dart#L462-L806)）。

### 5. 字体缩放、触感反馈与大字体适配破损
- **正文字号设置无法恢复「跟随系统」**：设置分段控件把 `system` 展示成 `standard` 且选项里没有「跟随系统」，用户一旦切过档位就再也回不去系统字号（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L1319)、[reading_text_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/reading_text_settings.dart#L6)）。
- **关闭震动后长按发帖依然震动**：底栏 `InkResponse` 与 `AppPressable` 默认启用了框架自带触感反馈，关闭 App 震动后长按依然触发系统震动，开启时则会双重震动（[glass_bottom_navigation.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/glass_bottom_navigation.dart#L132)、[app_pressable.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_pressable.dart#L15)）。
- **欢迎页小屏/大字号可能溢出**：[welcome_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/onboarding/welcome_page.dart#L128-L212) 用固定 `Column + Spacer` 而非可滚动布局。

### 6. 设置搜索、JSON 备份与存储命名空间断层
- **8 项可见设置漏进 JSON 备份**：后台多任务模糊、长按打开新微博、底栏点击模式、详情操作栏左右位置、信息流转评赞按钮、显示 IP 属地、会员徽章显示、热搜开关均未进 JSON 备份/恢复（[backup_payload.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/settings/backup/backup_payload.dart#L30-L145)）。
- **恢复备份里的「默认首页板块」会被「上次阅读版面」盖掉**：恢复默认板块时未重置 `_lastHomeBoards`（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L423)）。
- **设置搜索漏掉真实标题和子页面开关**：比如搜「Swipe between Home boards」「Post detail action bar」或子页面内的「Wi-Fi 仅在 Wi-Fi 下检查」搜不到（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L1689-L2071)）。

---

## 二、视觉、组件与细节一致性问题（P2）

### 1. 绕过 `lib/ui/` 的裸 Material 控件仍有 131 处
- 好消息：`AlertDialog`、`showDialog`、`showModalBottomSheet`、`SnackBar`、`ElevatedButton`、`Chip`、`Switch`、`RefreshIndicator` 均为 **0 违规**。
- 遗留债务（分布于 47 个文件）：
  - `TextButton`：64 处（如 `post_detail_page.dart`、`feed_list.dart`、`follow_groups_page.dart`、`auto_pagination.dart`）
  - `ListTile`：37 处（如 `chat_pages.dart`、`chat_group_page.dart`、`official_blocking_page.dart`、`profile_people_page.dart`、`hot_search_feed.dart`）
  - `FilledButton`：16 处；`Divider`：7 处；`OutlinedButton`：4 处；`Checkbox`：2 处；`Card`：1 处（[chat_pages.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_pages.dart#L1291)）。

### 2. 顶栏、状态栏遮罩、图标与底部安全区漂移
- **搜索页缺少 `StatusBarScrim`**：首页和消息页都有，但多分类搜索开启毛玻璃顶栏时没有状态栏渐变遮罩（[search_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/search/search_page.dart#L705-L858)）。
- **保存图标还有 2 处漏网**：离线保存库与存储页入口仍未统一为 `Icons.save_outlined`（[offline_library_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/offline_library_page.dart#L435)、[storage_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/storage_page.dart#L140)）。
- **图片/视频查看器细节分叉**：图片查看器里底部的 `LIVE` 胶囊与「查看原图」按钮位置重叠竞争；远程视频的更多菜单漏了「保存」项；编辑历史缩略图无法点开大图（[image_viewer.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/image_viewer.dart#L721-L781)、[video_viewer.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/video_viewer.dart#L52)、[edit_history_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/edit_history_page.dart#L165)）。
- **9 个独立列表页底部缺少系统 Home Indicator 安全区留白**：设置页、关注/粉丝、黑名单、官方屏蔽、通知设置、存储、备份、编辑历史等使用固定 `padding` 覆盖了默认底部安全区（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L1550)、[storage_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/storage_page.dart#L72) 等）。
- **对比度与 AMOLED 细节**：设置搜索框在 AMOLED 纯黑下背景 `#121212` 且无边框（对比度仅 1.12:1）；欢迎页绿色完成文字 `#2E7D32` 在深色/纯黑下偏暗；部分认证徽章文字对比度低于 4.5:1（[client_shell.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/client_shell.dart#L2023)、[welcome_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/onboarding/welcome_page.dart#L248)、[user_name.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/identity/user_name.dart#L52-L107)）。
- **信息流卡片配置不一致**：搜索、主页、独立订阅、离线库、浏览历史渲染 `PostCard` 时关闭了 `showFullTextLink` 和 `timelineImages`，导致同样一条微博在首页和搜索/主页里展示形态不同（[search_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/search/search_page.dart#L1066)、[profile_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_page.dart#L1555)）；此外各页面点进帖子详情时传的 `PostDetailApi` 不统一（部分没带桌面补全）。
- **iOS 状态栏点击回顶覆盖不全**：仅覆盖主壳与部分独立页，分组时间线、超话详情、离线库、历史、关注/粉丝等长列表未接入 `StatusBarScrollToTop`。
- **切号/退出清理小缝隙**：个人主页内搜 `SearchPage` 缺 session 绑定；私信列表 `PageStorageKey` 未带 UID；退出登录清理漏掉两份官方偏好缓存。

---

## 三、推荐分波整改路线（按投入产出比排序）

### Wave 1 — 立刻可见的高感知一致性止血（建议优先）
1. **消灭英文界面中英混杂**：把 [welcome_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/onboarding/welcome_page.dart)、底栏点击模式设置、模型兜底文案（`微博用户`/`微博视频`/`查看图片`/`微`/`群聊`）全部接入 ARB，同时修复欢迎页可滚动与深色绿色对比度。
2. **统一 `PostCard` / `PostDetailApi` / 媒体细节**：全站所有帖子列表统一开启 `timelineImages` 与 `showFullTextLink`、共享同一个带桌面补全的 `PostDetailApi` 工厂；补齐搜索页 `StatusBarScrim`、最后 2 处 `Icons.save_outlined`、图片查看器 `LIVE` 与「查看原图」防重叠布局、9 个列表页底部 `SafeArea` 留白、AMOLED 搜索框边框、以及关闭震动时彻底禁用框架长按震动。
3. **修复设置与备份缺口**：把遗漏的 8 项偏好接入 JSON 备份/恢复、正文字号补回「跟随系统」、恢复备份默认板块时清理冲突的上次版面记录。

### Wave 2 — 核心交互与状态同步统一（治本）
1. **全局帖子/关系变更事件总线**：在 `PostDetailPage` / `ProfilePage` 完成点赞、收藏、评论、转发、编辑、删帖、置顶、关注、拉黑后，立即同步所有已挂载的列表卡片（彻底消灭“详情页点了赞返回列表没亮”）。
2. **统一底栏刷新、登录恢复与分页契约**：修复消息/我的页双击底栏刷新目标；统一所有列表的登录失效恢复入口（给出「去登录」而非死循环「重试」）；分离分页去重与游标终止逻辑；补齐群聊/通知/分组成员等头像用户名主页跳转。

### Wave 3 — UI 组件层彻底收口（工程长期一致性）
1. 在 `lib/ui/` 补齐统一的 `AppTextButton` / `AppRow`（支持富文本标题与头像）/ `AppCheckbox`，分批替换剩余的 131 处裸 `TextButton` / `ListTile` / `FilledButton` / `Divider` / `Card`，并接入自动化 lint 守卫防回流。
