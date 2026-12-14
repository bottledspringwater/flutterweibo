# iOS 27 底栏预设试用

2026-11-29，按用户要求仅将紧凑悬浮底栏改为 `liquid_glass_widgets 1.22.0` 的 `GlassThemeData.ios27` 和 `GlassTabBar.bottom`。不引入 GlassScaffold，不改变一级页面和已有滚动控制器，不增加系统底部安全区遮罩。外层保留系统安全边距与 16 横向最小留白，目标尺寸为每项 64、高 64，窄屏等分收缩。应用亮暗主题显式传给局部 GlassTheme。

## 许可证与演示对比

包使用 [MIT 许可证](https://github.com/sdegenaar/liquid_glass_widgets/blob/main/LICENSE)，此次使用无购买、订阅或授权密钥要求。随应用分发时保留第三方许可声明，依赖许可证继续由 Flutter 许可证注册表收录。

[渲染档位说明](https://pub.dev/packages/liquid_glass_widgets#glass-quality-modes)：Native iOS 27.0 是苹果原生控件的参考；Flutter Premium 是完整折射路径，Flutter Standard 是较轻的近似路径。这是效果／渲染方式对比，Premium 与 Standard 都在同一个免费开源包内，并非付费套餐。包的 iOS 27 预设并不意味着运行了 UIKit UITabBar，也不保证与 Apple Music 逐像素一致。

本次保留预设默认 Premium；不额外调整折射、色散或膨胀强度。启动预热本地 shader，失败记录到现有诊断；底层按图形引擎能力回退。没有接入自适应帧率质量控制，不能称作已验证自动省电。真实 GPU 开销和最低系统设备的表现仍需要真机测量。

## 导航交互

原有图标、选中图标、未读标记和标签映射为 GlassTab。玻璃渲染含两层裁切标签，无障碍仍只有一个 tab 语义节点。组件内保留按压与拖动视觉反馈，应用只在手势完成后提交最终选择，取消不跳转，防止触点起点提前打开页面或误触回顶／刷新。回顶、重复点击刷新、可选订阅／超话和页面状态保留沿用 ClientShell。

## 回退

修改集中在 `lib/navigation/glass_bottom_navigation.dart`、`lib/navigation/client_shell.dart` 和 `lib/main.dart` 的预热。试用前壳文件保存在 `work/ios27-glass-trial/client_shell.before.txt`。回退时仅还原原底栏构造和自身材质、移除预热及新包依赖，随后恢复相应测试定位；不要用整文件覆盖后续功能修改。安全区和 extendBody 的现有修复继续保留。

## 验证记录

- 全量 `flutter test --no-pub`：965 项通过，命令总耗时 102.0 秒。
- `flutter analyze --no-pub`：无问题，命令总耗时 6.7 秒。
- Android Debug APK：构建通过，Gradle 38.0 秒，命令总耗时 40.6 秒。
- iOS Simulator Debug：构建通过，Xcode 30.2 秒，命令总耗时 47.8 秒。
- iPhone Air / iOS 27.0 保留数据覆盖安装后启动，已看到实际时间线透过玻璃底栏、整项胶囊选中层及五个等分入口。截图：`work/ios27-glass-trial/ios27-preview.png`。
- 按压／拖动、取消与第二触点、选中语义、未读标记保留、窄屏六入口、亮暗主题及一级页面导航有本地回归；独立源码复审无遗留待修问题。
- Android 10 / Medium_Phone 保留数据重启、非流式覆盖安装成功，已实际显示英文深色主题五入口玻璃底栏和背后信息流。截图：`work/ios27-glass-trial/android-preview.png`。启动日志确认 Impeller OpenGLES 与 LiquidGlass 初始化完成。首次流式安装阻塞和宿主 ColorBuffer 错误记录为模拟器环境问题，未清除数据、未停用系统安装验证。

以上是 Debug 与模拟器验证，不代表双端真机耗电、长期性能、最低系统真机或全部辅助功能视觉验收。
