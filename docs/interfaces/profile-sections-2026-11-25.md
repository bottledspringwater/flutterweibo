# 个人主页动态栏目（2026-11-25）

## 观察结论

用户圈出的行是**主页栏目**，与微博列表下方的「全部／原创」筛选是不同层级。不能固定成所有账号都有同样七项。

本次使用 Codex 内置浏览器并保留原会话，只读观察：

- 公开创作者主页：桌面显示精选、微博、视频、超话、音频、相册、文章，共七项；移动网页显示精选、微博、超话、相册，共四项。
- 另一账号的桌面主页：精选、微博、视频、相册，共四项。这里只记录栏目数量和类型，不保存该账号身份或私有内容。
- 公开创作者的视频页包含全部视频／赞过的视频；桌面点击视频、音频、文章分别进入 `tabtype=newVideo/audio/article`。
- 移动 JSON 的 `tabsInfo.tabs` 给出该用户四个栏目及各自 `containerid`。相册的 `filter_group` 另外提供图片墙、头像专辑、相册专辑。

所以栏目存在账号差异，也存在端差异。本次样本不能证明所有账号、权限、地区或未来版本只有这些类型。

## 读取契约与实现

桌面配置来自 `/ajax/profile/info?uid=...` 的 `data.tabList`，使用 `name` 作为标识、`tabName` 作为标题。移动配置来自 `/api/container/getIndex?type=uid&value=...` 的 `data.tabsInfo.tabs`，保留标题、类型、容器和 `filter_group`。忽略显式隐藏项，校验返回的用户 UID。

合并时保留桌面顺序、补移动端独有项；已适配的桌面类型使用对应接口，未知类型优先沿用服务端提供的移动容器，否则保留官方网页入口。栏目标题来自服务端；客户端新增的「赞过的视频」等固定文案使用 ARB 本地化。

| 栏目 | 桌面读取接口 | 参数与续页 |
| --- | --- | --- |
| 精选 | `/ajax/profile/featuredetail`、`/ajax/profile/myhot` | 首次精选块；热门微博 `uid/page/feature=2`。块内更多入口保留官方地址 |
| 微博／文章 | `/ajax/statuses/mymblog` | `uid/page/feature=0或10`，续传 `since_id`；空页有推进中的游标时可继续，`bottom_tips_visible` 停止 |
| 视频 | `/ajax/profile/getWaterFallContent` | `uid/cursor`；`next_cursor=-1` 到尾 |
| 视频子栏 | `/ajax/profile/getVideoTab` | 异步发现 `attitude_visible` 和 `playlists`，不会阻塞主栏目显示 |
| 赞过的视频 | `/ajax/profile/getLikeList` | `uid/cursor`；权限仍由微博响应决定 |
| 视频合集 | `/ajax/profile/getCollectionList` | `cid/cursor/tab_code=0/has_header`；当前接合集默认概览，章节和付费子流程保留官方视频页入口 |
| 旧视频／小视频 | `/ajax/profile/getprofilevideolist`、`/ajax/profile/gettinyvideo` | `uid/cursor`，兼容旧包装 `video_detail_vo`；小视频 `count=20` |
| 音频 | `/ajax/profile/getAudioList` | `profile_uid/cursor` |
| 相册 | `/ajax/profile/getImageWall` | `uid/sinceid/has_album`，读取图片及 `album_list` |
| 专辑 | `/ajax/profile/getAlbumDetail` | `containerid/since_id`；去掉官网实现中已知的 `&background=ffffff` 后缀 |
| 超话 | `/ajax/profile/getSuperTopicInfo` | `owner_uid`；读取 `soul.statuses`、`hot.statuses` 和更多链接 |
| 移动栏目与子栏 | `/api/container/getIndex` | 使用响应给出的 `containerid`，按 `cardlistInfo/pageInfo` 的 `since_id` 或 `page` 续页 |

原生内容复用现有微博卡、媒体播放器和图片查看器；图片墙使用网格。栏目及子栏目独立保存数据、游标和阅读位置。接近末尾自动续页，失败保留已有内容并允许重试，重复游标停止。未适配内容可从「在微博中打开」访问父栏目，合成的本地类型不会直接作为官方 `tabtype`。

实现：`lib/profile/profile_sections.dart`、`profile_api.dart`、`profile_section_controller.dart`、`profile_section_view.dart`、`profile_page.dart`。网络层仅增补明确的只读 GET 路由。

## 证据与限制

接口契约还核对了保存的官网脚本 [desktop-index-Xve1TSN5.js](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js)：

- 主配置／动态组件注册：字符偏移约 `5483964..5489000`。
- 相册／专辑：`5312779..5319214`；文章／音频：`5328153..5330484`。
- 微博的 `page + since_id` 和空页逻辑：约 `5343260`。
- 精选与热门：`5400991..5403338`；合集：约 `5419591`。
- 新视频／超话／旧视频：`5465004..5473600`。

本次直接导航桌面 JSON 返回 `Forbidden`，因此不把它记录成桌面 JSON 实时成功验收；栏目展示和路由是浏览器可见证据，具体接口结构主要由既有官网脚本佐证。移动目录 JSON 已实读成功；相册返回的后续容器在该次直访返回 `ok=0`，完整非空专辑内容仍需客户端会话验证。

最终验证：`flutter test --no-pub` **491 项通过**，`flutter analyze --no-pub` 无问题。

本地测试覆盖动态栏目、不同端合并、未知类型、独立状态、短列表补页、失败重试、旧请求晚返回、文章空页续接、专辑地址归一和网页回退。测试替身不等于真实账号全量验收。尚需 iOS／Android 实际会话验证非空音频／相册／文章、点赞隐私、付费视频合集及各栏目两页以上内容；没有执行真实社交写入或清除会话。
