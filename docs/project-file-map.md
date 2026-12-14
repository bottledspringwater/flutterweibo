# FlutterWeibo 项目重要文件与位置总览

> 本文档列出 `flutterweibo`（`com.flutterweibo.app`）项目中最核心的目录、已构建安装包、入口、业务模块、原生通道、资源与文档位置，所有路径均为**完整路径且可直接点击打开**。

---

## 1. 项目根目录与环境位置

| 用途 | 完整路径（可点击） |
| --- | --- |
| 主开发与构建目录（APFS） | [/Users/yu/Documents/Codex/weibo-client](file:///Users/yu/Documents/Codex/weibo-client) |
| 外置硬盘同步镜像（exFAT） | [/Volumes/1TB-970/MacArchive/Documents/Codex/2026-10-01/codex-2/outputs/weibo_session_probe](file:///Volumes/1TB-970/MacArchive/Documents/Codex/2026-10-01/codex-2/outputs/weibo_session_probe) |
| GitHub 纯源码导出目录（本地） | [/Users/yu/Documents/Codex/flutterweibo-github](file:///Users/yu/Documents/Codex/flutterweibo-github) |
| GitHub 纯源码导出目录（外置硬盘） | [/Volumes/1TB-970/MacArchive/Documents/Codex/2026-10-01/codex-2/outputs/flutterweibo-github](file:///Volumes/1TB-970/MacArchive/Documents/Codex/2026-10-01/codex-2/outputs/flutterweibo-github) |
| Flutter SDK | [/Users/yu/Documents/Codex/flutter-sdk/bin/flutter](file:///Users/yu/Documents/Codex/flutter-sdk/bin/flutter) |

### 已构建安装包清单

| 包类型 | 完整路径（可点击） | 大小 | 构建时间 | 说明 |
| --- | --- | --- | --- | --- |
| Android Debug APK（最新 `v1.17`） | [/Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-debug.apk](file:///Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-debug.apk) | 306.1 MB | 2026-12-09 10:23 | 含全部最新改动，支持 `flutter run` 热重载调试 |
| Android Release（arm64-v8a，主力真机） | [/Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-arm64-v8a.apk](file:///Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-arm64-v8a.apk) | 64.5 MB | 2026-12-09 10:25 | 正式签名分架构精简 Release 包（现代 64 位安卓手机） |
| Android Release（armeabi-v7a） | [/Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-armeabi-v7a.apk](file:///Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-armeabi-v7a.apk) | 70.7 MB | 2026-12-09 10:25 | 正式签名 32 位老旧安卓设备包 |
| Android Release（x86_64） | [/Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-x86_64.apk](file:///Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-x86_64.apk) | 70.7 MB | 2026-12-09 10:25 | 正式签名 x86_64 模拟器/平板包 |
| Android Release（全架构通用包） | [/Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-universal.apk](file:///Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-universal.apk) | 185.3 MB | 2026-12-09 10:25 | 正式签名全架构 fat Release 包 |
| iOS Release（未签名 IPA，最新 `v1.17`） | [/Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-unsigned.ipa](file:///Users/yu/Documents/Codex/weibo-client/build/releases/flutterweibo-1.17-release-unsigned.ipa) | 21.3 MB | 2026-12-09 10:22 | 含全部最新改动，可用于 AltStore / SideStore / Sideloadly / TrollStore 自签安装 |

### 根目录关键文件
- [/Users/yu/Documents/Codex/weibo-client/pubspec.yaml](file:///Users/yu/Documents/Codex/weibo-client/pubspec.yaml) — 依赖、字体（含 `NotoColorEmojiNew.ttf`）、资源与包信息（`flutterweibo` `v1.17`）
- [/Users/yu/Documents/Codex/weibo-client/analysis_options.yaml](file:///Users/yu/Documents/Codex/weibo-client/analysis_options.yaml) — Dart 静态分析与 lint 规则
- [/Users/yu/Documents/Codex/weibo-client/l10n.yaml](file:///Users/yu/Documents/Codex/weibo-client/l10n.yaml) — 多语言 ARB 生成配置
- [/Users/yu/Documents/Codex/weibo-client/AGENTS.md](file:///Users/yu/Documents/Codex/weibo-client/AGENTS.md) — 工程规范、UI 约束（禁止裸 Material 控件、`StatusBarScrim` 复用等）
- [/Users/yu/Documents/Codex/weibo-client/CONTEXT.md](file:///Users/yu/Documents/Codex/weibo-client/CONTEXT.md) — 项目背景与架构上下文
- [/Users/yu/Documents/Codex/weibo-client/README.md](file:///Users/yu/Documents/Codex/weibo-client/README.md) — 项目简介与运行说明
- [/Users/yu/Documents/Codex/weibo-client/常用指令.md](file:///Users/yu/Documents/Codex/weibo-client/常用指令.md) — 常用构建、调试与同步命令备忘
- [/Users/yu/Documents/Codex/weibo-client/bootstrap.sh](file:///Users/yu/Documents/Codex/weibo-client/bootstrap.sh) — 环境初始化脚本

---

## 2. 应用入口与全局 UI 设计系统

- [/Users/yu/Documents/Codex/weibo-client/lib/main.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/main.dart) — 应用主入口、顶层导航壳、主题/语言/后台模糊包裹与初始化
- [/Users/yu/Documents/Codex/weibo-client/lib/onboarding/welcome_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/onboarding/welcome_page.dart) — 初次启动引导界面（登录账号 + 消息通知权限 + 后台电量无限制 + 后台自动启动 + 跳过）
- [/Users/yu/Documents/Codex/weibo-client/lib/ui](file:///Users/yu/Documents/Codex/weibo-client/lib/ui) — 统一 UI 组件库（所有页面应复用此目录组件，避免直接使用裸 Material 控件）：
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_theme_data.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_theme_data.dart) — 浅色 / 中性深色 / AMOLED 纯黑（`#000000`）主题、卡片分割线（`appCardDividerColor`）
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_glass.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_glass.dart) — LiquidGlass 玻璃材质底层实现与降级回退
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/glass_top_actions.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/glass_top_actions.dart) — 顶部沉浸式组合玻璃按钮（`GlassCircleButton`、`GlassPillButton`、`GlassActionGroup`）
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/status_bar_scrim.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/status_bar_scrim.dart) — 全局自适应状态栏渐变遮罩（浅色白雾 / 深色黑雾）
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/background_blur_shield.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/background_blur_shield.dart) — 后台多任务切换时的隐私模糊遮罩
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_dialog.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_dialog.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_sheet.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_sheet.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_toast.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_toast.dart) — 统一弹窗、底部表单与轻提示
  - [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_pill_button.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_pill_button.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_pressable.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_pressable.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_section.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_section.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/ui/app_ui.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/ui/app_ui.dart) — 胶囊按钮、按压态、分组卡片与统一导出

---

## 3. 核心业务模块（`lib/`）

### 3.1 导航与首页板块
- [/Users/yu/Documents/Codex/weibo-client/lib/navigation/glass_bottom_navigation.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/glass_bottom_navigation.dart) — 底部纯图标导航栏（50px 贴底）
- [/Users/yu/Documents/Codex/weibo-client/lib/navigation/home_board_navigation.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/navigation/home_board_navigation.dart) — 首页顶部标签栏与内嵌板块管理面板（正常 3 列网格 / 编辑态纵向拖拽排序）

### 3.2 信息流与媒体查看
- [/Users/yu/Documents/Codex/weibo-client/lib/feed](file:///Users/yu/Documents/Codex/weibo-client/lib/feed) — 信息流列表（含持久化时间线「查看新微博」、信息流「回到刚才」与设置/刷新联动）、卡片渲染、长按菜单、转评赞操作栏、收藏与赞页及交互设置
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/image_viewer.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/image_viewer.dart) — 图片查看器（支持 Live Photo 长按直接 HTTP Range 流式播放与静音控制）
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/video_viewer.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/video_viewer.dart) — 视频与微博直播查看器（支持直播 HLS/回放原生一步直达、仅音频后台收听界面、系统音量/亮度调节、静音开关、手势控制手动开关、应用内/外悬浮窗与后台播放）
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/weibo_live_api.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/weibo_live_api.dart) — 微博直播间接口解析（`show_pc_live.json` + `/l/pc/anchor/live` 兜底与 `t.cn` 短链安全重定向展开）
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/floating_video_overlay.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/floating_video_overlay.dart) — 应用内拖拽悬浮窗 / 仅音频迷你胶囊、系统画中画 / 硬件音量亮度 / 锁屏控制桥接与媒体播放偏好设置
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/media_system_control.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/media_system_control.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/feed/video_playback_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/video_playback_settings.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/feed/feed_refresh_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/feed_refresh_settings.dart) — 平台媒体控制桥接（含直播标识与后台播放控制）、媒体播放偏好与自动播放开关，以及冷启动与消息自动刷新偏好设置
- [/Users/yu/Documents/Codex/weibo-client/lib/text/topic_links.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/text/topic_links.dart) — 普通 `#话题#` 搜索作用域（`TopicLinkScope`）与话题 URL 解析
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/media_viewer_surface.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/media_viewer_surface.dart) — 媒体查看器下拉惯性关闭手势容器
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/media_save_button.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/media_save_button.dart) — 媒体离线保存按钮（统一磁盘图标）
- [/Users/yu/Documents/Codex/weibo-client/lib/feed/ip_location_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/feed/ip_location_settings.dart) — 全局「显示 IP 属地」开关

### 3.3 帖子详情与评论
- [/Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/post_detail_page.dart) — 帖子详情页（顶部 LiquidGlass 组合按钮、楼中楼内联展开/收起、热门多图评论、`v1.14` 移除详情页回到刚才）
- [/Users/yu/Documents/Codex/weibo-client/lib/detail/entry_meta_line.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/entry_meta_line.dart) — 评论与转发条目的顶部两行元信息（头像顶对齐用户名 + `时间 · IP属地`）
- [/Users/yu/Documents/Codex/weibo-client/lib/detail/edit_history.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/edit_history.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/detail/edit_history_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/detail/edit_history_page.dart) — 已编辑标签、严格校验避免未编辑微博误报已编辑、本地持久化编辑历史归档与点击老版本完整还原展示（支持版本切换与携带会话生成原图分享长图）

### 3.4 个人主页与账号资料
- [/Users/yu/Documents/Codex/weibo-client/lib/profile/profile_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_page.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/profile/profile_chrome.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_chrome.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/profile/profile_tab_swipe_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_tab_swipe_settings.dart) — 统一经典 Twitter 风格用户主页与共享组件（Android 回到顶部按钮、我的页方案 B 吸顶与吸顶栏回顶、他人主页随页滑动标签栏、仅微博页「继续浏览」、可开关左右滑动切页设置）
- [/Users/yu/Documents/Codex/weibo-client/lib/profile/profile_navigation.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_navigation.dart) — 全站头像与用户名点击跳转主页入口
- [/Users/yu/Documents/Codex/weibo-client/lib/profile/profile_section_view.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/profile_section_view.dart) — 主页子标签（微博/评论/赞/收藏/相册顶部分类胶囊/历史）
- [/Users/yu/Documents/Codex/weibo-client/lib/profile/weibo_official_settings_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/profile/weibo_official_settings_page.dart) — 官方设置与屏蔽过滤视图

### 3.5 私信与通知
- [/Users/yu/Documents/Codex/weibo-client/lib/messages/messages_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/messages_page.dart) — 私信与通知列表、顶部「一键已读」、横向滑动切换、消息页 `@我的` 与 `评论` 会话内回到刚才位置记忆（支持内嵌「我的」页面时关闭）
- [/Users/yu/Documents/Codex/weibo-client/lib/messages/chat_media_bubbles.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_media_bubbles.dart) — 私信图片/视频/转发微博卡片气泡（无图转发卡片回退显示原博主头像）
- [/Users/yu/Documents/Codex/weibo-client/lib/messages/chat_attachment_viewer.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/chat_attachment_viewer.dart) — 私信附件全屏查看器
- [/Users/yu/Documents/Codex/weibo-client/lib/messages/notifications/notification_platform.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/messages/notifications/notification_platform.dart) — 通知权限与 Android 电池优化无限制原生通道封装

### 3.6 搜索与超话
- [/Users/yu/Documents/Codex/weibo-client/lib/search/search_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/search/search_page.dart) — 一体化搜索主界面（上搜索框、下 10 项分类栏 + 漏斗筛选 + 本地检索融合）
- [/Users/yu/Documents/Codex/weibo-client/lib/search/advanced_search.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/search/advanced_search.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/search/advanced_search_sheet.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/search/advanced_search_sheet.dart) — 高级搜索筛选模型、`s.weibo.com` HTML 解析器与底部半屏筛选面板
- [/Users/yu/Documents/Codex/weibo-client/lib/supertopics/super_topics_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/supertopics/super_topics_page.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/supertopics/followed_topic_feed.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/supertopics/followed_topic_feed.dart) — 超话社区与已关注超话回退流

### 3.7 账号会话与网络传输
- [/Users/yu/Documents/Codex/weibo-client/lib/session/account_session.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/session/account_session.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/session/account_switcher.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/session/account_switcher.dart) — 多账号会话与切换
- [/Users/yu/Documents/Codex/weibo-client/lib/session/weibo_transport.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/session/weibo_transport.dart) — 微博请求层、Cookie 管理与桌面/移动端接口适配
- [/Users/yu/Documents/Codex/weibo-client/lib/session/session_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/session/session_page.dart) — WebView 登录页
- [/Users/yu/Documents/Codex/weibo-client/lib/session/cookie_backup.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/session/cookie_backup.dart) — 配置备份边界（JSON 备份严格不含 Cookie/Token）

### 3.8 设置中心、离线缓存、分享与其他
- [/Users/yu/Documents/Codex/weibo-client/lib/settings/app_preferences_store.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/settings/app_preferences_store.dart) — 统一的非敏感设置容器存储（`Application Support/preferences_v1.json`，原子写、旧 Keychain 透明迁移与删除墓碑，iOS 自签/Sideloadly 更新全量继承；凭据 Cookie/多账号仍严格隔离在 Keychain）
- [/Users/yu/Documents/Codex/weibo-client/lib/settings/background_blur_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/settings/background_blur_settings.dart) — 「后台多任务模糊」开关
- [/Users/yu/Documents/Codex/weibo-client/lib/reading/cached_image.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/cached_image.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/reading/offline_library_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/offline_library_page.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/reading/reading_position_settings.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/reading/reading_position_settings.dart) — 图片缓存、离线保存库与阅读位置记忆设置（首页含查看新微博与回到刚才、他人主页记录与续读提示）
- [/Users/yu/Documents/Codex/weibo-client/lib/sharing/post_share_poster.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/sharing/post_share_poster.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/sharing/post_share_page.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/sharing/post_share_page.dart) — 长图海报生成与导出（严格按最高清/原图及 `.sinaimg.cn` `/large/` 升级顺序加载，缓存命中缩略图时先预览并在后台拉取原图，九宫格横图按比例放大解码宽度）
- [/Users/yu/Documents/Codex/weibo-client/lib/sharing/media_share_menu.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/sharing/media_share_menu.dart) / [/Users/yu/Documents/Codex/weibo-client/lib/sharing/share_menu.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/sharing/share_menu.dart) — 分享菜单（双端统一 iOS 样式分享图标）
- [/Users/yu/Documents/Codex/weibo-client/lib/identity/user_name.dart](file:///Users/yu/Documents/Codex/weibo-client/lib/identity/user_name.dart) — 用户名渲染与简化版 SVIP/VIP 徽章
- [/Users/yu/Documents/Codex/weibo-client/lib/l10n](file:///Users/yu/Documents/Codex/weibo-client/lib/l10n) — 简中 / 繁中 / 英文 ARB 资源与生成的本地化代码

---

## 4. 原生平台代码（Android / iOS）

### Android
- [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/MainActivity.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/MainActivity.kt) — 主 Activity、高刷智能一次探测（LTPO 省电与省电模式尊重）、多任务截图隐藏
- [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/BatteryOptimizationNavigator.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/BatteryOptimizationNavigator.kt) — 电池优化白名单跳转
- [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/ChatFiles.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/ChatFiles.kt) — 私信文件/媒体原生保存与导出
- [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/AudioRecorder.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/AudioRecorder.kt) / [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/ImageVision.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/ImageVision.kt) — 录音与图像通道
- [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/MediaPlaybackController.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/MediaPlaybackController.kt) / [/Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/MediaPlaybackService.kt](file:///Users/yu/Documents/Codex/weibo-client/android/app/src/main/kotlin/com/flutterweibo/app/MediaPlaybackService.kt) — 系统音量/屏幕亮度、Android 系统画中画 PiP 与前台媒体通知后台播放服务

### iOS
- [/Users/yu/Documents/Codex/weibo-client/ios/Runner/AppDelegate.swift](file:///Users/yu/Documents/Codex/weibo-client/ios/Runner/AppDelegate.swift) / [/Users/yu/Documents/Codex/weibo-client/ios/Runner/SceneDelegate.swift](file:///Users/yu/Documents/Codex/weibo-client/ios/Runner/SceneDelegate.swift) — iOS 生命周期与原生通道注册
- [/Users/yu/Documents/Codex/weibo-client/ios/Runner/ChatFiles.swift](file:///Users/yu/Documents/Codex/weibo-client/ios/Runner/ChatFiles.swift) / [/Users/yu/Documents/Codex/weibo-client/ios/Runner/CloudBackup.swift](file:///Users/yu/Documents/Codex/weibo-client/ios/Runner/CloudBackup.swift) — 文件导出与云备份
- [/Users/yu/Documents/Codex/weibo-client/ios/Runner/MediaPlaybackController.swift](file:///Users/yu/Documents/Codex/weibo-client/ios/Runner/MediaPlaybackController.swift) — iOS 系统音量/屏幕亮度、`AVPictureInPictureController` 应用外画中画与锁屏/控制中心播放控制
- [/Users/yu/Documents/Codex/weibo-client/ios/Runner/Info.plist](file:///Users/yu/Documents/Codex/weibo-client/ios/Runner/Info.plist) — iOS 应用配置

---

## 5. 资源、文档与脚本

- [/Users/yu/Documents/Codex/weibo-client/assets/fonts/NotoColorEmojiNew.ttf](file:///Users/yu/Documents/Codex/weibo-client/assets/fonts/NotoColorEmojiNew.ttf) — 内置 Unicode 14/15/15.1 彩色 Emoji 补全字体
- [/Users/yu/Documents/Codex/weibo-client/assets/weibo_emoji](file:///Users/yu/Documents/Codex/weibo-client/assets/weibo_emoji) — 离线打包的微博内置表情图片
- [/Users/yu/Documents/Codex/weibo-client/docs/weibo-feature-roadmap.md](file:///Users/yu/Documents/Codex/weibo-client/docs/weibo-feature-roadmap.md) — 功能路线图与完成状态总表
- [/Users/yu/Documents/Codex/weibo-client/docs/ui-cleanup-audit-2026-12-01.md](file:///Users/yu/Documents/Codex/weibo-client/docs/ui-cleanup-audit-2026-12-01.md) — UI 清理与统一审计记录
- [/Users/yu/Documents/Codex/weibo-client/tool/audit_arb_references.py](file:///Users/yu/Documents/Codex/weibo-client/tool/audit_arb_references.py) — 检查未引用的 ARB 键（保持 0 冗余）
- [/Users/yu/Documents/Codex/weibo-client/test](file:///Users/yu/Documents/Codex/weibo-client/test) — 单元测试与 Widget 测试目录（含 [/Users/yu/Documents/Codex/weibo-client/test/app_preferences_store_test.dart](file:///Users/yu/Documents/Codex/weibo-client/test/app_preferences_store_test.dart)、[/Users/yu/Documents/Codex/weibo-client/test/universal_links_parsing_test.dart](file:///Users/yu/Documents/Codex/weibo-client/test/universal_links_parsing_test.dart)、[/Users/yu/Documents/Codex/weibo-client/test/weibo_live_and_audio_bg_test.dart](file:///Users/yu/Documents/Codex/weibo-client/test/weibo_live_and_audio_bg_test.dart) 等）
