# FlutterWeibo

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

跨平台第三方微博客户端，支持 Android 10+ 与 iOS 15+。

> **免责声明**：本项目仅用于技术学习与个人日常浏览，与微博官方无关；应用无任何自建中转服务器，所有账号会话、草稿、浏览历史与缓存均仅保存在本机，请遵守相关平台服务条款与法律法规。

## 下载安装（当前最新：v1.41）

点击下方文件直接下载，或前往 [GitHub Releases](https://github.com/bottledspringwater/flutterweibo/releases/latest) 查看全部版本（Android 已安装用户也可直接在「设置 → 关于与开源许可」内检查更新并校验 SHA-256 覆盖安装）：

| 文件名 | 适用设备 | 说明 |
| --- | --- | --- |
| [flutterweibo-1.41-release-arm64-v8a.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.41/flutterweibo-1.41-release-arm64-v8a.apk) | 绝大多数安卓手机（推荐） | 64 位 Android 首选（73.6 MB） |
| [flutterweibo-1.41-release-universal.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.41/flutterweibo-1.41-release-universal.apk) | 安卓全架构通用 | 不确定架构或分包无法安装时选用（209.3 MB） |
| [flutterweibo-1.41-release-armeabi-v7a.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.41/flutterweibo-1.41-release-armeabi-v7a.apk) | 老旧 32 位安卓设备 | 仅旧款 32 位设备需要（77.8 MB） |
| [flutterweibo-1.41-release-x86_64.apk](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.41/flutterweibo-1.41-release-x86_64.apk) | 安卓模拟器 / x86 平板 | 用于 x86_64 环境（80.6 MB） |
| [flutterweibo-1.41-release-unsigned.ipa](https://github.com/bottledspringwater/flutterweibo/releases/download/v1.41/flutterweibo-1.41-release-unsigned.ipa) | iOS（iPhone / iPad） | 未签名包（22.5 MB），需通过 AltStore / SideStore / Sideloadly / TrollStore 自签安装 |

- **Android 官方签名 SHA-256 指纹**：`6F:FC:43:72:CE:67:C7:37:27:26:BF:89:75:AB:C3:F1:B6:12:D5:FB:45:84:9A:E3:D0:4D:9B:9F:30:7C:73:E9`（后续版本沿用同一签名，可直接覆盖升级）。
- **iOS 安装说明**：未签名 IPA 需使用上述自签工具签名安装，或使用 Xcode 本地签名运行。

## 主要特性

- **界面与主题**：支持浅色、中性深色与 AMOLED 纯黑主题，内置中/英双语界面及高刷新率屏幕自适应。
- **时间线与主页**：支持自定义首页板块顺序、本地订阅流、阅读位置记忆、已编辑微博历史版本还原及头条文章阅读。
- **图片与视频**：支持高清大图与超长图置顶查看、多图与混排画廊一键批量保存原图、Live Photo 流式播放与配对保存、原生视频及直播播放、手动切换清晰度、外挂字幕 CC 与译文开关、长按 2.0× 倍速锁定与连点快进、手势调亮度/音量与锁屏下物理方向感知全屏切换、应用内悬浮窗/系统画中画与后台仅音频播放。
- **互动与搜索**：支持发帖/多图与草稿箱、评论楼中楼抽屉与热度/时间切换、转发链、应用内原生投票与撤回、多分类搜索与时间范围筛选及超话浏览。
- **多账号与私信**：支持多账号一键切换、私信与群聊会话以及后台消息提醒。
- **隐私与数据**：支持发布图片抹去 EXIF 元数据、后台多任务模糊遮罩、关键词/用户屏蔽过滤、纯配置 JSON 备份恢复以及本地浏览历史与离线缓存。

## 本地构建

环境要求：**Flutter 3.50+**、**Android 10+（JDK 17 / Android SDK 37）**、**iOS 15+（macOS / Xcode / CocoaPods）**，请完整保留 `third_party/flutter_inappwebview_android` 补丁目录。

```bash
flutter pub get
flutter gen-l10n
flutter analyze && flutter test
flutter build apk --release --split-per-abi
flutter build ios --release --no-codesign
```

## 许可协议

本项目自有代码基于 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`）发布。
第三方依赖及内置字体保留各自原始开源许可，声明可在 `assets/licenses/`、`third_party/` 及应用内「设置 → 关于与开源许可」中查看。
