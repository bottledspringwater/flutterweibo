# UI 清理、流程优化与分享长图方案记录

初次盘点于 2026-12-01，状态更新于 2026-12-02。阶段一至八的实现清单已收口，Slice 21 补齐 AMOLED 纯黑暗色。最新全量回归 1,280 项通过、7 项跳过、0 项失败，静态分析及业务层旧控件扫描均为 0。Android Debug APK 与 iOS 模拟器 Debug App 构建通过记录见 Slice 20。双端真机视觉、触感、小屏／大字号及真实线上验收继续在路线图跟踪。[路线图与验收边界](weibo-feature-roadmap.md#最近进展与验证边界)

## 设计基准与项目约定

遵循 [AGENTS.md](../AGENTS.md)：

- **视觉方向**：双端中性现代风，全面清理 Material 3 默认粗糙控件与生硬弹窗，使全应用质感与已接入 `liquid_glass_widgets` 的悬浮玻璃底栏保持协调。
- **系统安全区**：不为屏幕底部系统手势区单独添加模糊或渐变模糊遮罩。
- **分页与列表**：所有滚动续页列表继续统一复用 [auto_pagination.dart](../lib/widgets/auto_pagination.dart) 中的 `AutoPagination` 与 `PaginationFooter`。
- **文案与风险确认**：删除、退出登录、隐私可见范围及发送结果未确认等提示，必须保留清晰的影响说明与必要确认。

---

## 一、改造前的默认控件盘点

Slice 1 开始前的 `lib/` 源码盘点显示，当时仅有 [auto_pagination.dart](../lib/widgets/auto_pagination.dart) 与 [status_bar_scroll_to_top.dart](../lib/widgets/status_bar_scroll_to_top.dart) 两个共享基础组件，尚未建立统一的 UI 组件库与交互基元，导致大量默认 Material 控件散落各处：

| 类别 | 改造前统计 | 当时的问题 |
| --- | --- | --- |
| **全局主题 (`ThemeData`)** | [main.dart](../lib/main.dart) | 仅配置了 `ColorScheme.fromSeed(0xff167d9a)` 与细分割线，未统一卡片、按钮、输入框、弹窗圆角与表面层级；M3 默认 `surfaceTint` 导致弹窗、菜单和卡片出现偏色底，与玻璃底栏质感割裂。 |
| **轻提示 (`SnackBar`)** | **82 处 / 28 个文件** | 直接调用系统默认全宽黑底 `SnackBar`：连续触发未清队列、易与悬浮底栏位置打架，成功/普通/错误提示缺乏语义层级。 |
| **弹窗与弹出菜单** | `AlertDialog` **13 处** / `SimpleDialog` **2 处** / `PopupMenuButton` **15 处** / `showModalBottomSheet` **4 处** / `DropdownButton` **3 处** | 5 种弹出形态混用：详情三点菜单在 `PopupMenuItem` 里硬塞 `ListTile`（[post_detail_page.dart](../lib/detail/post_detail_page.dart)）；可见范围切换用老式 `SimpleDialog`（[post_detail_page.dart](../lib/detail/post_detail_page.dart)）；分享菜单是无标题无把手的裸 `BottomSheet`（[share_menu.dart](../lib/sharing/share_menu.dart)）；危险操作（退出登录、删除）在弹窗中与取消按钮同色同权（[client_shell.dart](../lib/navigation/client_shell.dart)）。 |
| **列表与设置行** | `ListTile` **108 处** / `SwitchListTile` **11 处** / `RadioListTile` **2 处** / `CheckboxListTile` **2 处** / `ExpansionTile` **3 处** | 大量使用默认 `ListTile` + `Card`，行距、副标题字号与图标对齐松散，缺少统一的现代分组列表样式。 |
| **分段与筛选控件** | `SegmentedButton` **4 处** / `TabBar` **6 处** / `Chip` 类 **11 处**（`FilterChip` 1、`ChoiceChip` 4、`Chip` 6） | 切换控件存在多套互不统一的写法（带勾选厚胶囊 `SegmentedButton`、手写 `DecoratedBox` + `TextButton`、默认 `TabBar`、厚灰默认 `Chip`）。 |
| **按钮、输入与触感** | `TextButton` **72 处** / `IconButton` **50 处** / `FilledButton` **15 处** / `OutlinedButton` **8 处** / `TextField` **13 处** / `MaterialPageRoute` **60 处** / `HapticFeedback` **仅 1 处** | 全项目仅 [post_actions.dart](../lib/detail/post_actions.dart) 有 1 处触感反馈，卡片互动按钮还显式关闭了 `enableFeedback: false`（[post_action_button.dart](../lib/detail/post_action_button.dart)）；输入框边框与内边距各自为政。 |
| **界面文案与提示** | `lib/l10n/` **831 项** ARB 条目 + 业务代码内约 **111 处**中文硬编码 | 探针期技术话术外泄（如「不是 JSON 对象」「原生 Cookie」「桌面版／移动版会话」「内容 ID」）；自明开关与入口堆砌说明文式冗长副标题及过时文案（如「当前尚未实现离线保存」）；翻译腔多从句长报错与高频啰嗦 `SnackBar`；且仍有不少中文硬编码散落在 `l10n/` 之外。 |

---

## 二、改造前的核心使用流程痛点

以下沿用改造前的观察与文件入口。当前行为见阶段推进清单。

1. **发帖/编辑 vs 评论/转发「双轨割裂」与草稿箱死胡同**
   - [action_composer.dart](../lib/detail/action_composer.dart) 中，评论/转发（`widget.interaction == true`）已改为无边框输入 + 底部图标工具栏，但**发原帖和编辑微博**仍走旧分支：顶栏纯文字发送、粗黑 `OutlineInputBorder` 输入框、表情按钮塞在 `suffixIcon` 里，底部工具栏缺失。
   - [main.dart](../lib/main.dart) 从「我的 → 草稿」进入时，若无草稿会直接 push 一个只显示「暂无草稿」的空白页面，既没有「去写一条」入口，也没有提前在列表状态体现。
   - 编辑器有未发送内容时，点左上角关闭缺少清晰的防误触或草稿保存状态反馈。
2. **「我的」页身份感知弱与退出登录「弹窗套娃」**
   - [client_shell.dart](../lib/navigation/client_shell.dart) 顶部卡片始终是通用 `CircleAvatar(Icons.person_outline)` + 「我的微博」，未展示真实用户头像、昵称与身份标识。
   - [client_shell.dart](../lib/navigation/client_shell.dart) 点「账号与登录」先弹一次 `AlertDialog`，点「退出登录」再连弹第二个 `AlertDialog`。
   - [client_shell.dart](../lib/navigation/client_shell.dart) 将原生 `DropdownButton`、`SegmentedButton` 和大量 `SwitchListTile` 堆在同一长列表里，视觉节奏混乱。
3. **正文详情菜单操作缺少即时过渡反馈**
   - [post_detail_page.dart](../lib/detail/post_detail_page.dart) 从三点菜单点击「编辑」「可见范围」或「置顶」后，菜单立刻收起，随后需等待网络预检返回才弹出编辑器或 `SimpleDialog`；期间仅在顶部有一条细 `LinearProgressIndicator`。
   - 评论排序仍使用带勾 `SegmentedButton`，不可转发提示直接裸放默认 `Chip`。
4. **消息页二级分类「隐藏式交互」**
   - [client_shell.dart](../lib/navigation/client_shell.dart) 在「评论」或「@我的」Tab 下，用户必须**再次点击已经选中的当前 Tab** 才会弹出 `PopupMenuButton` 切换「收到/发出」或 `@` 子分类，可发现性极低。
5. **搜索与高级筛选体验割裂**
   - [search_page.dart](../lib/search/search_page.dart) 缺少现代一体化圆角搜索栏；个人主页内高级搜索直接堆叠默认 `ExpansionTile` + `FilterChip` + 系统 `showDatePicker`。
6. **全应用文案生硬冗长与说明文腔**
   - 普通弹窗与 `SnackBar` 频繁夹带探针期技术话术（如「不是 JSON 对象」「原生 Cookie」「桌面版／移动版会话」「内容 ID」「检查响应码」）。
   - 标题已清楚的设置项下面仍挂整句说明性副标题，甚至残留与现状矛盾的过时提示（如「当前尚未实现离线保存」）。
   - 报错提示常写成双从句长句子，且部分界面中文硬编码在业务文件里未收口到 ARB。

---

## 三、分阶段推进清单

### 阶段一：设计底座与通用组件库（`lib/ui/`）
- [x] 在 [app_theme_data.dart](../lib/ui/app_theme_data.dart) 定义全局主题并接入 [main.dart](../lib/main.dart)。统一亮暗中性表面、0.5 分割线、圆角与页面过渡，清除五类 Material 表面的默认偏色。
- [x] 建立 `AppPressable` 缩放与透明度反馈、`AppHaptics` 分级触感。按压动效遵循系统减少动态效果设置。
- [x] 建立通用 `showAppBottomSheet`、`showAppActionSheet` 与 `showAppConfirmDialog`，支持选中状态和危险操作。业务页面按后续阶段迁移。
- [x] 建立 `showAppToast`，替换当前和排队的旧提示，支持普通／成功／错误及可选操作。悬浮位置随 Scaffold 底栏布局，业务提示调用已统一迁移。
- [x] 建立 `AppSegmentedControl`、`AppSection`、`AppRow` 与 `AppSwitchRow`。
- [x] 制定并落地全量文案精简清扫（覆盖 [app_zh.arb](../lib/l10n/app_zh.arb) / [app_en.arb](../lib/l10n/app_en.arb) 831 项及硬编码中文）：剔除探针期内部术语与重复解释副标题，删除过时说明，轻提示收敛为短词（删除、退出、改为公开、拉黑和发送／删除未确认仍保留关键提醒），硬编码统一迁入 ARB。

Slice 2 已将业务页面的轻提示统一为 `showAppToast`，保留媒体保存与分享的重试入口。诊断报告保留登录状态码等排查信息。

### 阶段二：核心阅读与互动主链路（首页 · 卡片 · 正文详情）
- [x] 清理首页顶栏与板块切换菜单，替换默认偏色 `AppBar` 与生硬下拉，与悬浮玻璃底栏视觉统一。
- [x] 打磨 [post_card.dart](../lib/feed/post_card.dart) 与 [post_action_button.dart](../lib/detail/post_action_button.dart)：优化作者栏信息密度、超话标签胶囊样式、转发引用框层次，开启点赞轻量动效与触感反馈。
- [x] 清理 [post_detail_page.dart](../lib/detail/post_detail_page.dart)：三点菜单改用 `showAppActionSheet`，预检请求期间提供明确轻加载状态；优化转发/评论/赞切换栏与轻量评论排序控件；美化不可转发提示条。

Slice 3 使用中性首页顶栏和共享板块面板，当前板块带勾选，管理入口在长列表滚动时固定可见。微博卡片使用紧凑超话胶囊、带细边框的引用面和 0.5 逻辑像素分割线。点赞保留点击与长按入口，并随系统设置调整动效。

Slice 4 将详情三点与评论互动菜单迁移至共享底部面板。可见范围显示当前项，改为公开和删除保留影响提示，删除使用危险色。编辑、可见范围、置顶和删除的联网等待在顶栏显示进度。三栏切换使用细指示条和选择触感，评论排序使用共享分段控件，不可转发使用圆角提示条。

### 阶段三：创作、分享与「帖子生成分享长图」
- [x] 统一 [action_composer.dart](../lib/detail/action_composer.dart)：让发原帖、编辑微博与评论/转发共用同一套无边框清爽输入 + 底部图标工具栏，并将可见范围选择器升级为现代底部面板。
- [x] 优化草稿关闭与空草稿流程：编辑未发送内容关闭时提示确认或自动保留状态；消除「空草稿空白页」死胡同，提供直接新建入口。
- [x] 升级 [share_menu.dart](../lib/sharing/share_menu.dart) 为共享底部分享面板，展示作者与摘要，系统分享单独分组。图片和视频也使用共享面板，保留下载进度、取消和原始视频入口。
- [x] 新增「帖子生成分享长图」功能（已接入分享面板与实时预览页）：
  - **版式与界面**：唯一版式采用**紧凑全宽**，长图作者栏不显示用户名右侧 VIP 会员标识；预览页顶栏为 `× | 生成长图 | ⋯`（去掉冗余「重置」），底色（纯白／暖纸／柔灰／深色）与多图竖排展开、显示配图、计数、热评与二维码开关（默认关闭仅显示原帖文字链接，开启后显示二维码）全部收进右上角 `⋯` 菜单。热评默认关闭，开启后最多显示三条，隐藏评论作者会员标识。底栏为保存到相册和系统分享。详见 [实现规格](superpowers/specs/2026-12-01-post-share-poster-design.md)。
  - **渲染架构**：独立纯展示组件 `PostSharePoster` + `SingleChildScrollView` 内嵌 `RepaintBoundary` 全尺寸离屏导出；未展开长微博自动补拉完整正文与高清图；视频显示封面及播放标识，Live Photo 配图显示静态同心圆。
  - **跨机型一致性**：使用 `390` 的固定画布逻辑宽度与显式导出 `pixelRatio`（不随设备硬件 DPI 浮动）；长图内头像与配图 `cacheWidth` 按导出倍率而非屏幕 `devicePixelRatio` 计算，避免低分屏导出发糊；外层锁定 `TextScaler.noScaling` 并使用 `StrutStyle(forceStrutHeight: true)` 对齐 iOS 与 Android 行高。
  - **防白块与超长图保护**：导出前等待头像、配图和可见微博表情的首帧及画布绘制完成；计算 `logicalHeight * pixelRatio`，超过 GPU 纹理安全高度阈值时自动按比例下调导出倍率防止黑图或崩溃。
  - **通道复用**：导出 PNG 临时文件后直接复用 [media_saver.dart](../lib/feed/media_saver.dart) 的 `weibo/media_save` 相册通道与 `SharePlus` 系统分享。

### 阶段四：消息、搜索与超话流程提效
- [x] 消息页（[client_shell.dart](../lib/navigation/client_shell.dart) & [messages_page.dart](../lib/messages/messages_page.dart)）：把隐藏的「二次点击 Tab 弹菜单」改为显式轻量二级筛选条；统一通知列表与聊天列表行视觉。
- [x] 搜索页（[search_page.dart](../lib/search/search_page.dart)）：采用现代一体化圆角搜索框与快捷清除；重做主页高级搜索条件面板（替换默认 `ExpansionTile` + `FilterChip`）。
- [x] 超话与订阅页：清理散落的默认 `ChoiceChip`、`OutlinedButton`、`FloatingActionButton` 与管理菜单。

### 阶段五：「我的」、个人主页与设置体系收敛
- [x] 「我的」页（[client_shell.dart](../lib/navigation/client_shell.dart)）：顶部展示真实头像、昵称与账号状态；将「账号信息 + 退出登录」收敛为一次清晰面板与危险确认，消除连环 `AlertDialog`。
- [x] 设置中心与各功能子页（外观、导航、过滤、存储、通知、诊断）：全面替换为 `AppSection` / `AppRow` 分组列表，淘汰 `DropdownButton`、`SwitchListTile` 与厚重 `SegmentedButton`。

### 阶段六：视觉稳定性与防闪动／防跳动清理

- [x] **根页面视口高度稳定**。[主壳](../lib/navigation/client_shell.dart) 的一级页面共用全高视口，外层顶栏占位移到各页面内。内嵌顶栏自行处理顶部安全区。滚动显隐、状态栏回顶和悬浮底栏留白沿用原有交互。
- [x] **玻璃底栏松手时保持目标选中**。父级选中状态接管前持续显示手势目标，父级拒绝时回落。拖出后松手取消切换，保留减少动态效果和每项单节点无障碍语义。[玻璃底栏](../lib/navigation/glass_bottom_navigation.dart)
- [x] **启动时稳定应用布局偏好**。首帧同步使用预读的底栏、消息布局和首页板块偏好。凭据匹配时，等待账号验证期间预留已启用的订阅入口。首次打开已就绪的页面同步构建。[主壳](../lib/navigation/client_shell.dart)、[延迟构建](../lib/navigation/deferred_tab_page.dart)
- [x] **固定消息顶栏 Tab 宽度**。@我的、评论、赞、聊天使用等宽短标签，未读徽标叠加，二级筛选胶囊固定在列表上方。[主壳](../lib/navigation/client_shell.dart)
- [x] **消息分类独立滚动状态**。@我的、评论、赞分别持有滚动控制器，首次打开后保留列表，隐藏列表暂停自动续页。[主壳](../lib/navigation/client_shell.dart)
- [x] **缓存图片首帧连续显示**。头像、配图和续读缩略图同步复用近期文件并启用 `gaplessPlayback`。换号或清理时同步失效，文件淘汰时移除对应记录。[头像与配图](../lib/reading/cached_image.dart)、[续读缩略图](../lib/reading/reading_thumbnail.dart)
- [x] **动态数字等宽**。转评赞、评论回复数、数字未读角标和视频进度与时长使用 `FontFeature.tabularFigures()`。[互动按钮](../lib/detail/post_action_button.dart)、[帖子详情](../lib/detail/post_detail_page.dart)、[视频卡片](../lib/feed/post_videos.dart)、[视频播放器](../lib/feed/video_viewer.dart)

本阶段由 Slice 8 收官。专项加入一级页面逐帧视口测量、延迟确认与拖出取消、同步首帧、热图换号隔离和等宽数字检查。[专项测试](../test/visual_stability_test.dart)

### 阶段七：官方设置同步与媒体扩展补齐

- [x] 方案 A 后台刷新与通知提醒优化。iOS 切后台重提刷新，Android 更新提醒渠道及省电设置入口，最近检查显示简短结果。

- [x] 同步官方隐私、水印与资料摘要。设置中心提供同账号只读摘要、离线回显和手动刷新。当前官网读值逐项对照与移动上传水印行为仍待实测。
- [x] 接入官方屏蔽词与单帖过滤。账号隔离缓存、只读分区、手动刷新和范围／期限过滤已接入。当前线上非空字段与真实续页仍待验证。[实现与边界](blocking-and-filters.md)
- [x] 补齐 Live Photo 配对分享与发布核查。已验证双端交给系统分享的文件列表与格式。保存的官网脚本缺少配对发布契约，真机接收结果待验收。[实现与证据](live-photo-save-and-labels.md)
- [x] 扩展流式视频保存，支持静态单 Period DASH MP4 SegmentBase，已补齐自动化回归并同步路线图。真实微博样本和双端真机相册仍待验收。[范围与验证](stream-video-save.md)

### 阶段八：搜索体验与全量收口

- [x] 搜索实时联想词与本地搜索历史。全站关键词可直接检索，匹配用户可直达主页，最近搜索按账号及游客隔离，支持单条移除及确认清空。[搜索页](../lib/search/search_page.dart) · [专项测试](../test/search_suggestions_and_history_test.dart)
- [x] 头条文章与投票原生卡片及阅读器。原帖与转发引用共用卡片，文章先显示摘要并读取可用正文，V+ 与不可读文章回到应用内网页。投票只读展示已知统计，参与入口使用网页会话。[验证记录](weibo-feature-roadmap.md#2026-12-01-slice-15-头条文章与投票原生卡片验证)
- [x] 自定义关注分组时间线与分组成员查看。首页板块面板和「我的」均可进入关注分组。点分组打开独立时间线，成员列表自动续页并可直达个人主页。[验证记录](weibo-feature-roadmap.md#2026-12-01-slice-16-自定义关注分组与成员目录验证)
- [x] 稍后读／下载管理／浏览历史本地检索与批量清理。支持原帖及转发引用的作者和正文检索、「含媒体」筛选、全选与危险确认，下载和稍后读分别解除对应引用。[验证记录](weibo-feature-roadmap.md#2026-12-02-slice-17-离线库与浏览历史本地检索及批量清理验证)
- [x] 评论通知双端字段互补合并。收到、发出及 @我的评论保留桌面回复和原帖上下文，并补齐移动配图。关注人分类沿用桌面筛选，单端异常可从原位置重试。[验证记录](weibo-feature-roadmap.md#2026-12-02-slice-18-评论通知双端字段互补合并验证)
- [x] 全库残留旧控件清零与大图查看器打磨。设置行、折叠区块和菜单迁入共享组件。大图支持双击以触点为中心放大至 2.5 倍或复位，遵循减少动态效果设置。页码、已解码像素尺寸及 GIF／实况／已缓存状态随控制栏显隐。业务代码旧控件扫描为 0。[验证记录](weibo-feature-roadmap.md#2026-12-02-slice-19-残留旧控件清零与大图查看器打磨验证)
- [x] 分享长图附带热评精选与全量编译收口。开关默认关闭，最多三条并隐藏评论作者会员标识。全量回归、旧控件清零扫描、Android Debug APK 和 iOS 模拟器 Debug App 构建通过。[验证记录](weibo-feature-roadmap.md#2026-12-02-slice-20-分享长图附带热评与全量双端编译收口验证)

### 阶段八收尾 · Slice 21 AMOLED 纯黑暗色

- 「外观与语言」在三段外观选项下提供「纯黑背景（AMOLED）」共享开关行。固定浅色时开启会切到深色。跟随系统时，系统浅色继续使用浅色主题，系统深色使用纯黑。
- 页面底色与顶栏使用 #000000。卡片、分组、面板、弹窗与输入框采用深灰表面与细描边，玻璃底栏沿用现有材质。
- 主题模式与纯黑偏好按设备恢复。晚到的读取保留用户已作出的选择，保存失败显示错误轻提示并回滚。[主题与设置回归](../test/app_theme_test.dart) · [共享组件回归](../test/app_ui_primitives_test.dart)
- 固定 Flutter SDK 下，定向测试 26 项通过。全量 1,280 项通过、7 项跳过、0 项失败，静态分析与业务层旧控件扫描均为 0。双端真机观感待验收。[Slice 21 验证记录](weibo-feature-roadmap.md#2026-12-02-slice-21-amoled-纯黑暗色)

Slice 24 将编辑候选、表情与长图选项迁入共享底部面板。表情分类使用胶囊，超话同步使用共享开关行。群聊选人保留勾选语义。业务层对旧弹窗、菜单、选择、折叠和按钮控件的扫描为 0。[回归记录](weibo-feature-roadmap.md#2026-12-02-slice-24-会话鉴权与换号隔离深度审查修复)
