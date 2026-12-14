# 帖子生成分享长图设计规格

更新日期：2026-12-02（已实现，双端真机待验证）。

## 1. 入口与数据准备

- **扩展 `ShareContent`**：在 [share_content.dart](../../../lib/sharing/share_content.dart) 中让 `ShareContent.post(WeiboPost post)` 保留原始 `WeiboPost? post` 引用；扩展 `ShareButton` / `showShareMenu`（[share_menu.dart](../../../lib/sharing/share_menu.dart)）支持可选传入 `getJson`（来自时间线 [post_card.dart](../../../lib/feed/post_card.dart) 与详情页 [post_detail_page.dart](../../../lib/detail/post_detail_page.dart)）。
- **分享菜单入口**：当 `content.post != null` 时，`showShareMenu` 增加「生成长图」选项；个人主页分享（`ShareContent.profile`）不显示该入口。
- **全文补齐与会话隔离**：进入预览页时先立即渲染 `initial` 帖子，同时若提供了 `getJson`（且正文疑似截断或需要最新信息），后台按当前 `ReadingStore` / `PostDetailApi.fetchPost(post.id)` 补拉完整长文与高清图；异步返回前校验页面仍在栈内且账号代际未变。

- **热评来源**：优先使用详情页已加载的热度排序评论。从时间线进入或没有可用候选时，开启开关才请求热门评论首屏。按页面和账号代际校验，过期响应直接丢弃。空结果或加载失败时提示，长图仍可导出。

## 2. 界面布局与精简交互（遵循 `AGENTS.md`）

- **顶栏**：左 `×` 关闭、中「生成长图」（英文 `Long image`）、右 `⋯` 选项按钮；**不设「重置」按钮**，不显示冗余像素尺寸副标题。
- **右上 `⋯` 选项面板**（采用简洁现代底部面板或锚点弹出面板，不在 `PopupMenuItem` 里套臃肿 `ListTile`）：
  - **底色**：4 枚圆形色块——纯白（`#FFFFFF`）、暖纸（`#FBF7EE`）、柔灰（`#F5F7FA`）、深色（`#16181D`）；默认跟随当前应用亮暗（亮色默认纯白，暗色默认深色）。
  - **显示开关**：
    - `多图竖排展开`：默认关闭（即默认宫格拼图）；仅当主帖或转发帖包含超过 1 张图且「显示配图」开启时可用。
    - `显示配图`：默认开启。
    - `转评赞计数`：默认开启。
    - `附带热评`：默认关闭。开启后按热度顺序展示最多三条有正文的评论。
    - `原帖二维码`：默认关闭（底部仅显示 `@作者` + `m.weibo.cn/detail/{id}` 轻量文字链接）；开启后在右侧用纯 Dart 二维码包（`qr` + `CustomPainter`）绘制二维码并附「扫码看原帖」。
- **底栏**：单排显示「保存到相册」和「分享」。底栏背景沿用页面底色。
- **精简文案（ARB 统一维护）**：新增或调整文案写入 [app_zh.arb](../../../lib/l10n/app_zh.arb) 与 [app_en.arb](../../../lib/l10n/app_en.arb) 并重新生成本地化代码。使用短词反馈（如「生成长图」「已保存」「保存失败，请重试」「分享失败，请重试」「扫码看原帖」），避免冗长说明与内部技术词。

## 3. 长图排版组件 `PostSharePoster` 与跨机型一致性

- **唯一版式**：紧凑全宽，画布逻辑宽度固定为 `390.0`；外层预览区通过等比缩放容器（`FittedBox` / `SingleChildScrollView`）适配不同屏幕宽度，确保所有机型换行位置一致。
- **纯净作者栏**：头像 + 作者昵称 + 认证 V（若有）+ 发布时间/来源；**无论全局设置是否开启会员标识，长图内均不显示用户名右侧的 VIP 会员标识**。
- **内容元素**：完整正文（复用 `EmojiText` 渲染微博表情短码，`@提及` / `#话题#` 高亮）、超话标签、引用转发卡片、配图（宫格拼图或竖排大图；Live Photo 显示同心圆环静态角标；视频显示封面加居中播放角标）。
- **热评精选**：位于正文、媒体与转评赞下方、原帖链接及二维码上方。四种底色均可使用，显示昵称、评论正文和已知点赞数，隐藏会员标识，点赞数使用等宽数字。评论表情复用画布的预加载流程。
- **字号与行高锁死**：`PostSharePoster` 外层使用独立的 `MediaQuery` 锁死 `textScaler: TextScaler.noScaling` 与 `devicePixelRatio: exportPixelRatio`，文本统一定死 `height: 1.6` 与 `StrutStyle(height: 1.6, forceStrutHeight: true)`，消除 iOS/Android 默认字体行高与系统大字号差异。

## 4. 离屏导出、防白块与 GPU 安全保护

- **图片解码尺寸**：海报内头像与配图的 `cacheWidth` 按 `logicalWidth * exportPixelRatio` 计算，**不读取屏幕 `MediaQuery.devicePixelRatioOf(context)`**，防止低分屏手机导出发糊。
- **预加载与帧同步**：导出 `RenderRepaintBoundary.toImage(pixelRatio: exportPixelRatio)` 前，预加载海报内的头像、主帖/转发配图（优先复用 `ReadingStore` / `CachedImage` 本地缓存）与可见表情资源，并等待 `WidgetsBinding.instance.endOfFrame`。
- **GPU 最大纹理保护**：基准导出倍率为 `3.0`（即 `1170 px` 宽）；若测得 `logicalHeight * 3.0 > 10000`，则自动按比例下调 `exportPixelRatio = (10000 / logicalHeight).clamp(1.2, 3.0)`，避免超长图文触发黑图或纹理溢出。
- **导出通道复用**：生成的 PNG 写入临时目录后，相册保存复用 [media_saver.dart](../../../lib/feed/media_saver.dart) 的 `MethodChannel('weibo/media_save')`（支持从本地已生成文件直接发布到相册），系统分享复用 `SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'image/png')]))`，并处理页面关闭或账号切换时的取消保护。


## 5. 实现与验证边界

- [预览页](../../../lib/sharing/post_share_page.dart)与[长图画布](../../../lib/sharing/post_share_poster.dart)共用固定宽度版式。使用最近浏览缓存补足截断正文。详情返回时按主帖和转发原帖分别保留已有完整正文及缺省媒体。
- 导出优先读取当前账号的本地媒体，再尝试高清、浏览或缩略图来源。等待画布上的图片和表情就绪后绘制，加载失败的资源使用预览里的占位内容。
- 降到 1.2 倍后仍超过 10,000 像素时，显示保存或分享失败提示并保留预览。
- 二维码使用 `qr` 4.0.1，BSD 三条款许可证由 Flutter 随资源包的 `NOTICES.Z` 交付。
- 专项自动化覆盖二维码开关、亮暗底色、引用图排版、跨 DPI 排版、真实 PNG 及尺寸、换号与页面关闭、相册调用和系统分享参数。双端真机权限、保存结果、第三方接收和实际扫码仍待验证。
- 固定 Flutter 3.50.0／Dart 3.14.0 验证。分享专项 21 项通过，全量 1,120 项通过、0 失败，7 项原有宿主 FFmpeg 测试按默认配置跳过。静态分析无问题，Debug 资源包构建通过。
- Slice 20 长图画布专项 17 项通过，覆盖热评开关、来源与会话隔离、三条上限、会员标识隐藏、四种底色、字号隔离及含表情的真实 PNG。Android Debug APK 与 iOS 模拟器 Debug App 在干净的 APFS 副本内完成构建。
