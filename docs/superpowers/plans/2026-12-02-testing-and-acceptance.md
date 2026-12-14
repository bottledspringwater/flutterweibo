# 微博客户端测试与验收执行方案

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans，按批次执行并保留证据。此计划建立不等于App测试已执行；先核对本轮范围，不自动启动旧设备探针。

**Goal:** 逐步验证当前roadmap的可靠性、系统交付与真实权限，复现后修复，不把已有代码或旧成功记录当成本轮验收。
**Architecture:** 以现有单元／Widget测试为底层，独立模拟器合成测试验证原生，指定账号只读核对与指定目标写后回读分别关闭条件。所有结果按平台与尝试号保存，不覆盖失败记录。
**Tech Stack:** Flutter／Dart、现有Node桥接回归、Android／iOS模拟器与真机、已有原生诊断核心工具。
**Spec:** [roadmap](../../weibo-feature-roadmap.md)、[历史问题](../../weibo-reliability-review-2026-12-02.md)、[测试清单](../../testing/test-cases.md)。

## Global Constraints

- 不改动用户取消事项：实况发布、独立收到转发、搜索无限加载、内容流后台刷新等不进入测试目标。
- 真实发送、资料／隐私／关系写操作只在本轮指定账号、对象和次数范围执行；旧的一次发送授权不复用。
- 测试包隔离或事先核对签名；不卸载正常App、不清现有登录／数据，`--no-uninstall`不是保护保证。
- 测试／构建串行。网页只用Codex内置浏览器已有会话，不读取凭据绕过验证。
- 失败／超时／skip／环境缺失均不算通过；报告只留脱敏证据。更新roadmap时写清平台和证据层级。

## Review Focus

- 前后台恢复与进程重建不同，需TC-003／004／005分别验收。
- 部分数据成功不能被另一来源失败抹成整体无数据，见TC-007–009。
- 新关注总数相同不等于没有新事件，见TC-011／012，先核对协议。
- 打开客服或GET可能有副作用，见TC-025／026，不用候选历史探针作常规只读测试。
- 文件下载、系统提交与接收方实际打开是三种证据，见TC-027–034／040。

## 交付文件与当前进度

- [x] 建立[测试入口](../../testing/README.md)、61项[清单](../../testing/test-cases.md)、[现有自动化映射](../../testing/automation-map.md)、[结果模板](../../testing/run-record-template.md)。
- [x] 所有新轮次状态初始为未执行，历史1,169项及双端构建单列为参考基线。
- [ ] 以下批次待后续实际执行；本轮建清单不代替执行，不为方便而自动改生产数据。

## 批次0：准备环境、样本与记录

**输入：** 测试清单、当前源码／构建、账号别名、设备清单。
**产出：** 一份由[模板](../../testing/run-record-template.md)复制的新运行记录、样本／授权矩阵、源码及签名摘要。

- [ ] 确认源码目录、Flutter版本、依赖锁文件及本轮变更；无Git提交时保存文件SHA-256清单。
- [ ] 查设备并记录OS／API／型号／导航方式；最低系统、真机或必要非空样本缺失分别标阻塞。
- [ ] 确认账号A/B、关系对照、测试帖／群／素材，RO与W操作分开；敏感标识只存本机受保护对照，不进普通报告。
- [ ] 核对正常App包名／签名／已有数据；设备探针的包名必须独立，或真实会话包已核对同签名。
- [ ] 按用例生成本轮逐平台结果行，不预填通过。

宿主准备命令（同一终端继续使用这些变量；运行编号每轮更换，mkdir已存在则停止，避免覆盖日志）：

```bash
cd /Users/yu/Documents/Codex/weibo-client
set -euo pipefail
export FLUTTER_SUPPRESS_ANALYTICS=true
export XDG_CONFIG_HOME=/Users/yu/Documents/Codex/weibo-feature-evidence/config
export PUB_CACHE=/Users/yu/.pub-cache
WEIBO_FLUTTER=/Users/yu/Documents/Codex/flutter-sdk/bin/flutter
WEIBO_TEST_RUN_DIR=/Users/yu/Documents/Codex/weibo-feature-evidence/runs/2026-12-02-local-01
mkdir -p /Users/yu/Documents/Codex/weibo-feature-evidence/runs
mkdir "$WEIBO_TEST_RUN_DIR"
"$WEIBO_FLUTTER" --version 2>&1 | tee "$WEIBO_TEST_RUN_DIR/sdk.log"
"$WEIBO_FLUTTER" devices 2>&1 | tee "$WEIBO_TEST_RUN_DIR/devices.log"
```

## 批次1：L0本地可靠性回归

**文件：** [映射表](../../testing/automation-map.md)列出的`test/`；Node的两个`.cjs`需单独执行。
**产出：** 准确命令、退出码、通过／失败／skip数及完整日志；优先对照TC-001–024／035–039。

- [ ] 先执行本次修改涉及的现有专项；如需修缺陷，先把最短触发链写成失败回归，再最小修复。
- [ ] 配置宿主FFmpeg／FFprobe并确认可执行，否则流式真实合并项记跳过，不能与含该验证的基线作同等声明。
- [ ] 串行跑分析、全量Flutter、Node桥接；失败先定位并修复，再重跑原专项及受影响范围。
- [ ] 核对没有No tests ran、超时未断言和被误计的skip；多源／账号迟到／未知写入结果不得只有成功路径。

```bash
export STREAM_TEST_FFMPEG=/Users/yu/Documents/Codex/weibo-stream-evidence/host-tools/ffmpeg
export STREAM_TEST_FFPROBE=/Users/yu/Documents/Codex/weibo-stream-evidence/host-tools/ffprobe
test -x "$STREAM_TEST_FFMPEG"
test -x "$STREAM_TEST_FFPROBE"
"$WEIBO_FLUTTER" analyze --no-pub 2>&1 | tee "$WEIBO_TEST_RUN_DIR/analyze.log"
"$WEIBO_FLUTTER" test --no-pub --concurrency=4 2>&1 | tee "$WEIBO_TEST_RUN_DIR/flutter-tests.log"
node --test test/login_status_js_test.cjs test/login_diagnostics_js_test.cjs 2>&1 | tee "$WEIBO_TEST_RUN_DIR/js-tests.log"
```

1,169是已有一次基线，不是今后固定期望数量；新增／删除／skip均要解释。此处已启用pipefail，tee成功不能掩盖测试失败。

## 批次2：L1合成原生与正常构建

**入口：** [流式合并](../../../integration_test/stream_mux_live_test.dart)、[实况准备](../../../integration_test/live_photo_prepare_test.dart)、[Android诊断核心](../../../android/tools/test_native_diagnostics.sh)、[iOS诊断核心](../../../ios/NativeDiagnosticsTests/main.swift)。
**产出：** TC-033、TC-052的两端原生结果及正常包构建，不能关闭真机系统交付条件。

- [ ] 先复核／整理隔离运行器：白名单仅合成用例，配置快照和异常退出恢复，构建后核对独立包名再安装；无安全运行器时不直接在正常客户端跑Flutter集成安装。
- [ ] 分别在两端执行流式6场景和实况prepare；记录各项实际执行和skip。测试不联网、不写相册、不发送。
- [ ] 执行诊断核心宿主工具；缺Kotlin／Java／Swift工具链则只阻塞此分支，不临时升级整套SDK。
- [ ] 恢复正常配置，编译正常主入口并核对输出包名；未获必要安装范围时只构建、不覆盖安装。

正常构建命令（串行，不能带探针target或临时包名）：

```bash
"$WEIBO_FLUTTER" build apk --debug --no-pub 2>&1 | tee "$WEIBO_TEST_RUN_DIR/android-build.log"
"$WEIBO_FLUTTER" build ios --simulator --debug --no-codesign --no-pub 2>&1 | tee "$WEIBO_TEST_RUN_DIR/ios-build.log"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' build/ios/iphonesimulator/Runner.app/Info.plist
```

期望正常Android `com.example.weibo_session_probe`、iOS `com.example.weiboSessionProbe`。Android可用当前SDK的`aapt dump badging`核对APK；工具版本以本机安装为准，不硬编码不存在的版本。

## 批次3：L2会话、分页与只读内容

- [ ] 先跑TC-001–014：每次只改变一个生命周期／网络变量，覆盖真实pause→resume；用例不符就记录最短复现，不扩展到所有接口无界请求。
- [ ] 再跑TC-024／025、TC-035／038、TC-042–047、TC-049–051／054／056–061的RO分支；接近末尾的普通列表验证自动续页，固定搜索验证不续页。
- [ ] 官网与App对照必须同账号／分类／时间边界；空样本不关闭非空目录、权限和长历史条件。
- [ ] 客服先监测目标历史尝试，禁止普通候选接口；真实Home→恢复与受控回调结果分别记。不得运行整个`integration_test/`目录。
- [ ] 新关注跨重启记录服务器计数与本地显示，先确认语义再决定D01实现；没有新事件样本不把总数相同当通过。

**停止条件：** 意外退出、清数据、旧账号泄漏、额外发送／写入、错误对象跳转时立即停止该链，保存最少必要诊断并修复；不通过重新登录或删除缓存掩盖现场。

## 批次4：L3媒体和指定写入

- [ ] TC-027–032／034分别检查文件字节／格式、系统相册或分享面板、接收应用导入；许可失败／取消不报成功。iOS实况文件对与接收方是否支持分开记。
- [ ] W用例TC-015–019／021–023／026／036–037／048／055先核对仍有效的既有授权是否覆盖具体对象和次数，覆盖后直接执行，不逐项重复确认；缺失条件一次汇总。先做可逆小样本再扩展。未指定对象则该行阻塞，其他无依赖用例继续。
- [ ] 每次写后回读，隐私再用关系对照账号查看；网络不确定只核对，不自动重发。客服发送最多本轮批准次数。
- [ ] 按批准办法清理测试帖、关系、群动作及接收文件；任何不可逆变更单独说明，不用批量“恢复默认”清理。

## 批次5：真机后台、诊断与发行

- [ ] TC-005／040–041／053／059：无调试器、同签名升级、系统自然后台调度／通知点击与诊断投递。
- [ ] 自然调度先记录计划观察窗（如30–60分钟初次观察），系统未调度则延长或阻塞；人工强制触发必须另记为“强制验证”，不能冒充自然唤醒。
- [ ] 保留版本对应dSYM／Android映射，受控测试仅在独立包中；系统未投递不能判“无崩溃”。
- [ ] 记录同机Profile／Release帧时间、内存与能耗基线，分别测glass、滚动和播放；先定位异常增长再设性能预算，不以Debug模拟器直接给真机结论。

## 批次6：复验与收尾

- [ ] 失败关联历史H编号、roadmap R/D编号，修复后重跑原场景与相邻状态；保留原失败、增加新尝试号。
- [ ] 检查双端／最低系统／真机必要行，未执行／阻塞不算通过；取消事项不占“完成率”的分母。
- [ ] 停止测试包、恢复正常配置／权限／网络，核对原数据。报告只保留脱敏截图和固定事件。
- [ ] 更新roadmap的相应验收条件与证据链接，哈希同步归档；不因为L0通过而删除仍需L3的待办。

当前方案只完成测试体系建立。以上未勾选项是后续执行批次，不要求用户在每个普通可逆步骤重复回复“继续”；涉及缺设备、真实写入对象或明确权限时才保留阻塞并继续其他可执行工作。
