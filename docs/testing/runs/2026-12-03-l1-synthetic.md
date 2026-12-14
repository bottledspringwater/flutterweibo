# 测试记录 — 2026-12-03 Stage E 双端 L1 合成媒体

## 环境与范围

- 时区为 Asia/Shanghai（UTC+08:00）。Android 于 04:49:34–04:51:45 执行，iOS 于 04:49:35–04:52:20 执行。
- 通过 Codex 和仓库隔离运行器执行 TC-033。源码目录无 Git 提交，记录了[探针、素材与运行器 SHA-256](evidence/2026-12-03-stage-e/l1-sources.sha256)及[原构建配置 SHA-256](evidence/2026-12-03-stage-e/l1-config.sha256)。
- App 版本为 0.1.0+1，Flutter 3.50.0（ab2912035e），Dart 3.14.0。Android 为 arm64 emulator-5554，Android 10／API 29。iOS 为 iPhone Air 模拟器，iOS 27.0，Xcode 27.2。
- 使用 Debug 和 Flutter VM Service。Android 测试包 `com.example.weibo_session_probe.syntheticl1` 的签名证书 SHA-256 为 `3d245412ce6d976b9d588f25482ac897e63f714f8e205c1f3c9d13bfd5b8245e`。iOS 测试包 `com.example.weiboSessionProbe.syntheticl1` 使用模拟器 ad-hoc 签名。构建后先核对 APK／App 的实际标识，再启动设备测试。
- 两台设备均已有正常应用。Android 比较安装路径、应用 ID、更新时间及数据目录元信息，iOS 比较应用和数据容器路径。前后快照的[脱敏 SHA-256](evidence/2026-12-03-stage-e/l1-installation.sha256)一致。探针使用独立临时副本和容器。
- 使用合成媒体和内存中的网络替身，账号、系统通知、相册权限、语言、字号及辅助功能设置与这些断言无关。此前的设备验证未计入本轮。

## 操作边界

- 允许在独立包里写合成文件、调用本机合并和实况准备通道，以及清理该包及临时文件。
- 本轮设备测试只处理合成媒体。Cookie 冷启动探针依赖 seed、冷启动和 restore 两阶段，运行器对白名单之外的调用返回退出码 1。

## 执行结果

| 用例 | 平台 | 尝试 | 状态 | 实际观察 | 证据 |
| --- | --- | --- | --- | --- | --- |
| TC-033 流式合并 | Android 10 模拟器 | 1 | 6 通过 | TS、分轨 fMP4、静音、DASH、AES、DASH 尾段裁切均产出 MP4。FFprobe 核对一条视频轨，静音样本零音轨，其余一条音轨。时长符合 1.0 s 或尾段裁切的 0.75 s，容差 0.1 s。 | [Android Flutter 事件](evidence/2026-12-03-stage-e/l1-android.jsonl) |
| TC-033 实况准备 | Android 10 模拟器 | 1 | 1 通过 | Motion Photo JPEG 含 XMP 标记及嵌入的 MP4，释放通道返回后源文件仍由 Dart 持有。 | [Android Flutter 事件](evidence/2026-12-03-stage-e/l1-android.jsonl) |
| TC-033 流式合并 | iOS 27.0 模拟器 | 1 | 6 通过 | 同六种合成输入分别通过 MP4、轨道及 1.0 s／0.75 s 时长断言。 | [iOS Flutter 事件](evidence/2026-12-03-stage-e/l1-ios.jsonl) |
| TC-033 实况准备 | iOS 27.0 模拟器 | 1 | 1 通过 | PHLivePhoto 解码接受配对，JPEG 和 MOV 均保留直到 Dart 清理。 | [iOS Flutter 事件](evidence/2026-12-03-stage-e/l1-ios.jsonl) |

## 自动化与构建

实际执行命令如下。运行器为每个平台生成一个组合入口，入口只引用指定的两个文件。

```sh
tool/run_synthetic_l1_probes.sh --device emulator-5554 \
  --logs /tmp/weibo-stage-e-l1-android \
  integration_test/live_photo_prepare_test.dart integration_test/stream_mux_live_test.dart
tool/run_synthetic_l1_probes.sh --device B6B689D6-2BE7-4063-B86C-514DDFDCAADB \
  --logs /tmp/weibo-stage-e-l1-ios \
  integration_test/live_photo_prepare_test.dart integration_test/stream_mux_live_test.dart
```

| 范围 | 开始／结束 | 退出码 | 通过／失败／跳过 | 原始结果 |
| --- | --- | --- | --- | --- |
| Android 隔离构建和设备测试 | 04:49:34–04:51:45 | 0 | 7／0／0 | [Flutter JSON](evidence/2026-12-03-stage-e/l1-android.jsonl) |
| iOS 隔离构建和设备测试 | 04:49:35–04:52:20 | 0 | 7／0／0 | [Flutter JSON](evidence/2026-12-03-stage-e/l1-ios.jsonl) |

独立校验在 Android 副本改写之后、启动 Flutter 构建之前发送 SIGTERM。运行器捕获信号并返回 143，验证了两个构建文件恢复、本地源码哈希以及正式安装身份。[中断恢复日志](evidence/2026-12-03-stage-e/l1-termination.txt)

两个设备都实际调用包内 FFmpegKit／FFprobe。一共执行 14 项，无跳过或超时。设备探针未调用宿主二进制。

## 缺陷记录

本轮 TC-033 无合成媒体失败。Android 工具链报告 Kotlin 插件迁移提示，iOS 工具链报告 WebView 的 Swift Package Manager 支持提示，两次构建和测试均完成。

## 收尾与关闭

- 两端只清理 `.syntheticl1` 包，确认两端正常包安装身份和数据容器元信息一致。隔离副本恢复了原配置且校验通过，源码目录两份配置也通过同一份 SHA-256 清单。
- TC-033 的合成分支在两平台通过。真实微博清单、真机相册交付、系统分享接收方和真实账号仍需对应环境。静态单 Period DASH 的 SegmentBase 单列宿主回归，本轮设备探针中的 DASH 样本使用 SegmentTemplate。
