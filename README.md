# FlutterWeibo

一个使用 Flutter 构建的跨平台第三方微博客户端，支持 **Android 10+** 与 **iOS 15+**。注重纯净阅读体验、本地隐私保护、细腻的跨端交互与完整原生媒体能力。

> **免责声明**
> 本项目为开源第三方客户端，仅用于技术学习与个人日常浏览，与新浪微博官方无任何关联。应用无任何自建中转服务器，所有账号会话、Cookie、草稿、浏览历史及本地缓存均仅保存在用户本机设备中。请遵守相关平台服务条款与当地法律法规。

---

## 下载安装（当前最新：v1.22）

直接点击下方文件名即可下载，或前往 **[GitHub Releases 全部版本](https://github.com/bottledspringwater/flutterweibo/releases/latest)** 查看：

| 文件名（点击直接下载） | 适用设备 | 说明 |
| --- | --- | --- |
| [flutterweibo-1.22-release-arm64-v8a.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.22/flutterweibo-1.22-release-arm64-v8a.apk) | **绝大多数安卓手机（推荐）** | 现代 64 位 Android 手机首选，安装包体积最小（64.0 MB） |
| [flutterweibo-1.22-release-universal.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.22/flutterweibo-1.22-release-universal.apk) | **安卓全架构通用** | 不确定设备架构或 `arm64-v8a` 无法安装时下载此包（186.4 MB） |
| [flutterweibo-1.22-release-armeabi-v7a.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.22/flutterweibo-1.22-release-armeabi-v7a.apk) | 老旧 32 位安卓设备 | 仅旧款 32 位 Android 设备需要（70.3 MB） |
| [flutterweibo-1.22-release-x86_64.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.22/flutterweibo-1.22-release-x86_64.apk) | 安卓模拟器 / x86 平板 | 用于 x86_64 模拟器或平板设备（70.2 MB） |
| [flutterweibo-1.22-release-unsigned.ipa](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.22/flutterweibo-1.22-release-unsigned.ipa) | **iOS（iPhone / iPad）** | 未签名包（21.6 MB），需使用 AltStore / SideStore / Sideloadly / TrollStore 自签安装 |

- **Android 官方发布签名指纹（SHA-256）**：`6F:FC:43:72:CE:67:C7:37:27:26:BF:89:75:AB:C3:F1:B6:12:D5:FB:45:84:9A:E3:D0:4D:9B:9F:30:7C:73:E9`
- 后续官方版本均使用同一正式密钥签名，可直接覆盖升级。

---

## 核心特性

### 界面与设计系统
- **三套主题与高刷适配**：支持浅色、中性深色与 AMOLED 纯黑（`#000000`）主题；Android 端智能探测屏幕高刷新率并自动尊重省电模式。
- **LiquidGlass 毛玻璃交互**：顶部组合玻璃操作按钮、可开关的首页毛玻璃顶栏、自适应状态栏渐变遮罩与 50px 贴底纯图标导航栏。
- **多语言支持**：内置简体中文、繁体中文与英文三语本地化。
- **隐私保护**：支持后台多任务模糊遮罩（Android 防最近任务截图 / iOS 后台模糊）、无 Cookie/Token 泄露的纯配置 JSON 备份与恢复。

### 时间线、个人主页与阅读体验
- **灵活的首页板块管理、统一刷新与阅读位置**：自由开关与拖拽排序首页信息流板块，支持默认启动板块、统一全局标签左右滑动手势开关、双击底栏与顶栏快速回顶/触发原生下拉刷新（顶栏支持 4 档行为设置，默认「回顶并刷新」）、基于本地变更感知的 4 级 TTL 与风控退避刷新策略、持久化时间线「查看新微博」、信息流与消息「回到刚才」位置恢复（可在「设置 → 阅读位置记忆」独立开关）。
- **经典的个人主页、我的页面与头条文章阅读**：统一 Twitter 风格资料头与操作组件复用；支持关注分组完整管理（新建、重命名、删除、排序与批量分组调整）；个人主页识别展示「互相关注」与共同关注（静默快速加载），我的页面支持子标签滚动至状态栏下方吸顶、左划手势防跳位，他人主页支持「继续浏览」断点续读；支持头条文章、`geoshow` 与 V+ 文章免费试读段落/锁态提示加载、桌面版与备用接口回退、下拉刷新与失败重试。
- **本地订阅流**：不改动官方关注与特别关注关系，在本地聚合指定博主的独立时间线。
- **浏览历史与离线保存**：本地保存浏览记录（排除本人微博，支持图文筛选、搜索与批量管理）及离线媒体保存库；设置页统一管理缓存占用与配额。
- **已编辑微博历史还原**：自动本地归档已编辑微博的修订记录，点击蓝色「已编辑」进入编辑记录页后，点击任意历史版本即可完整还原当时排版（支持多版本即时切换与生成长图）。

### 媒体查看与原生播放
- **高清大图与实况照片（Live Photo）**：支持双击/双指缩放（超长图默认全宽置顶展示）、下拉惯性关闭、原图按需加载、Live Photo 长按流式播放及双端系统相册配对保存；支持 Live Photo 独立静音开关。
- **原生级视频与微博直播播放器**：
  - 支持微博直播与历史回放链接一步直达原生 HLS/回放播放（兼容已结束无回放提示），点进视频支持「自动播放」偏好开关，默认静音播放与播放器内一键静音切换；支持多候选流顺序兜底、播放中断自动重连与过期地址预检刷新；
  - 左右滑动直接调节**系统屏幕亮度**与**系统媒体音量**（退出自动还原亮度），支持双击 ±10s 与长按 2x 倍速；
  - 提供**视频手势控制与退出行为设置**（统一收口在播放器三点菜单与设置页：手势开关、以及退出至前页/后台时选择关闭、自动悬浮窗/系统画中画，或仅音频后台继续播放）；
  - **应用内悬浮窗与系统画中画（PiP）**：支持缩小为默认左下角停靠、记录上次位置且可一键收折的迷你播放器（含直播/仅音频胶囊），打开新视频自动替换旧悬浮窗，也支持 Android 原生 Picture-in-Picture 与 iOS 原生 `AVPictureInPictureController` 自动切换；
  - **后台与仅音频播放控制**：切为仅音频或退至后台后支持熄屏继续播放，并接入 Android 媒体通知控制与 iOS 锁屏/控制中心控制。
- **长图海报分享**：支持生成包含精确发布时间（`YYYY-MM-DD HH:mm`）与适配深浅主题的原图加载分享长图。

### 互动、搜索、超话与私信
- **完整社交交互**：支持发帖、多图/实况上传、草稿箱、点赞、转发、评论（含防风控手动探测展开折叠评论）、<=5 条内联展开与 >5 条独立楼中楼抽屉（支持热度/时间排序、删评、引用预览菜单及看图）、转发内联配图直开原生看图器、评论灰卡引用还原、正文与评论「复制全文」、读取系统默认长按触发时长的转评与新微博防误触长按、真实收藏状态同步与取消收藏、置顶、可见范围、屏蔽过滤；传输层采用前台优先调度、双端自动兜底、连接回收重连与脱敏报错诊断码。
- **一体化搜索与高级筛选**：覆盖综合、实时、热门、用户、视频、图片、超话等多分类，支持左右滑动切换与内置时间范围筛选条件面板。
- **多账号与消息通知**：支持多账号独立会话切换、私信/群聊（原生简洁 `@`/链接卡片解析、微博/图片/视频/语音卡片、气泡底部相对/绝对时间戳、长按气泡回复/复制/撤回/删消息与原生链接分享微博）与原生后台消息提醒（含首次启动权限引导向导）。

---

## 环境要求

- **Flutter**：3.50.0+（Dart 3.5+）
- **Android**：Android 10（API 29）及以上，构建需 JDK 17 与 Android SDK 37
- **iOS**：iOS 15.0 及以上，构建需 macOS、Xcode 与 CocoaPods

> 本仓库包含位于 `third_party/flutter_inappwebview_android` 的本地兼容性补丁，请完整保留该目录。

---

## 本地运行与构建

```bash
# 1. 获取依赖并生成多语言代码
flutter pub get
flutter gen-l10n

# 2. 运行静态分析与测试
flutter analyze
flutter test

# 3. 连接真机或模拟器运行
flutter devices
flutter run -d <device_id>
```

### 编译发布包

```bash
# Android 分架构 Release APK
flutter build apk --release --split-per-abi --build-name=1.21 --build-number=24

# Android 全架构通用 Release APK
flutter build apk --release --build-name=1.21 --build-number=24

# iOS 未签名 Release 构建（需在 macOS 上执行）
flutter build ios --release --no-codesign --build-name=1.21 --build-number=24
```

> iOS 真机安装可在 Xcode 中配置个人签名，或将构建产物打包为未签名 IPA 后通过 AltStore / Sideloadly / TrollStore 安装。

---

## 项目目录结构

```text
lib/
├── main.dart            # 应用入口、全局主题/语言/悬浮窗/后台隐私遮罩
├── ui/                  # 统一设计系统（LiquidGlass、按钮、弹窗、表单、主题）
├── navigation/          # 底部导航、首页板块管理、设置中心
├── feed/                # 信息流、帖子卡片、大图/Live Photo、视频与悬浮窗
├── detail/              # 帖子详情、评论楼中楼、发帖/互动、编辑历史还原
├── profile/             # 个人主页、栏目分页、订阅管理
├── messages/            # 私信、群聊、通知列表与后台提醒
├── search/              # 多分类搜索与高级筛选
├── supertopics/         # 超话社区与已关注超话流
├── reading/             # 浏览历史、离线缓存库、存储管理
├── session/             # 多账号会话、WebView 登录、请求传输层
├── settings/            # 官方设置、脱敏 JSON 备份恢复、隐私设置
├── sharing/             # 长图海报生成与系统分享
├── onboarding/          # 初次启动设置向导
└── l10n/                # 简中 / 繁中 / 英文 ARB 资源与生成代码
android/                 # Android 原生通道（音量亮度/PiP/前台媒体服务/高刷/自启动）
ios/                     # iOS 原生通道（音量亮度/PiP/锁屏控制/Live Photo 保存/iCloud 备份）
test/                    # 单元测试与 Widget 测试套件
```

---

## 开源许可

本项目基于 **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)** 协议开源。

第三方依赖与内置字体/组件许可声明位于 `assets/licenses/` 目录及应用内「设置 → 关于与开源许可」页面中。
