# 收藏标签

用户要求实现待办中的“按账号读取收藏标签、选择标签及按标签续页”。沿用现有 Flutter 页面和统一分页，不增加依赖，不扩展为新建、重命名、删除或给微博重新贴标签的写操作。依据持续自主开发要求直接完成实施和验证。

## 接口依据与边界

保存的官网脚本 `work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js`：`useCollectFav` 位于字符约285398，GET `/ajax/favorites/tags?page=N&is_show_total=1`，顶层 `tags`、`total_number`、`fav_total_num`、`unclassified_num`；行字段为 `id`、`tag`、`count`。按累计标签数与 `total_number` 判断续页。全收藏不带 `tid`，未加标签 `tid=-1`，自定义标签用其正整数ID。GET `/ajax/favorites/all_fav` 保留 `page`、`with_total=true` 和可选 `tid`，列表 `data.status`；终页由顶层 `total_page` 或 `count` 和 `data.total_number` 推导。

2026-11-28 Codex 内置浏览器确认官网收藏入口 `/u/favorites?page=1`，全部和未添加标签均显示11，点击未添加标签 URL 出现 `tid=-1`。此账号没有自定义标签。直接打开 JSON 地址返回 Forbidden，因此不能宣称已经实时抓到非空目录；旧官网采样已收到空 tags 及全部统计结构。非空、多页标签保留真实账号验证边界，不创建生产标签来制造样本。

## 交互方案（实现选择）

收藏专用筛选若放独立顶栏会重复占位；大量标签若直接排成横栏也会挤占内容。采用现有「收藏」Tab 内的下拉入口，切入收藏后再次点击打开标签选择面板，显示全部、未加标签及官网自定义标签（可用时附数量）。当前标签名称短显示，长名称省略，面板保留完整名；英文系统项集中在 ARB。点赞入口维持原行为。

标签目录、各标签微博、点赞各自保存分页状态；各个已打开范围分别保存滚动位置。收藏内容和标签面板都使用 AutoPagination/PaginationFooter；失败停自动请求，显式重试；短列表补页、重复页停止。切换不把旧范围的迟到结果写进新范围。移除当前标签时回到全部并清理其范围；改名同步到当前入口。

## 结构与隔离

- `AccountLibraryApi`: 新增 FavoriteTag、FavoriteTagPage 和 fetchTags；fetch 增加 tagId。私有读取每页验证桌面UID；可选 generation 在整个身份+内容请求链检查，主入口传桌面会话代次。严格校验UID、标签ID、页码、行结构、非负计数和游标范围，不把失败当空列表。
- `FavoriteTagsController`: 保存目录、下一页、累计条目、错误、请求代次；刷新保留旧可见目录，成功才替换；重复ID页不持续请求。特殊全部/未加标签为本地系统项。
- `FavoriteTagPicker`: 底部可滚动选择面板，复用共享分页，错误可重试、会话错误回原登录处理。选择只返回ID，不写官网。
- `AccountLibraryPage`: 各收藏标签 FeedController+ScrollController；切换复用，页面uid或api改变时丢弃旧范围。标签筛选控制与默认收藏内容独立，目录失败不阻断全部收藏。
- `WeiboTransport`: 只加入 GET `/ajax/favorites/tags` 精确路径，现有鉴权和主机边界保持。

TabBar 的原生整块点击／键盘操作处理入口，切入收藏仅切页，再次激活打开选择器。API 内跳过只有删除占位的页（每次最多五页），超限报错保留现有内容，不无限请求；各行单独验证，避免一个正常行掩盖其他坏行。主入口保留稳定 API 实例，明确替换 API 则清理私有范围，避免使用旧代次提供器。

不新增离线私有目录数据库；本任务按账号的含义为请求身份验证与页面内状态隔离，跨启动持久化未在所选范围要求中。

## 验证

先RED后GREEN：真实协议字段、目录续页/重复页/统计、标签内微博续页/终页/删除占位、非法或跨范围游标、账号错配/代次改变、长标签和英文、独立滚动和迟到响应、短列表自动补页、失败重试/切换/账号重建。最后全量Flutter测试、analyze、Android/iOS Debug编译；记录官网只读证据和真实非空样本限制。
