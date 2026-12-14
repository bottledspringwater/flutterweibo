# Post Visibility Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to implement in this session. No Git checkout exists; preserve in-place changes.

**Goal:** 补齐粉丝可见发布及本人已发布微博范围修改。

**Architecture:** 共用范围枚举区分发布与修改编码；专用策略从最新桌面帖子生成可改范围。PostActionsApi 校验两端身份与状态，写入后回读；详情入口确认后调用并更新共享快照。

**Tech Stack:** Existing Flutter 3.50.0, Dart, ARB/generated localizations and native cookie sessions; no new dependencies.

**Spec:** ../specs/2026-11-27-post-visibility-design.md

## Constraints and review focus

- 短中英文文案；隐藏／禁用未知和受限状态，公开前保留影响提醒。
- 发布好友圈6与修改好友圈2分别处理；粉丝范围10支持草稿恢复。
- 移动和桌面账号不匹配、确认期间换号或原帖变化时不写入。
- 不明确的写结果及回读失败不得显示成功或自动重试。
- 不主动操作真实用户微博的可见范围；保留真实写入验收边界。

## Tasks

- [x] 1. 核对保存的官网发布器和 modifyVisible 源码，保存只读真实桌面帖子结构采样。
- [x] 2. 为范围策略、协议映射、身份／状态变化和发布粉丝写失败测试；实现模型及 PostActions API、精确 transport 路由和诊断。
- [x] 3. 为详情菜单、取消确认、公开提醒和成功刷新写回归；接入 UI、ARB 和草稿。
- [x] 4. 全量测试、静态检查、双端构建；模拟器只读验证入口，更新清单与验证记录。

## 最终验证（2026-11-28）

- Flutter 3.50.0：全量 740 项测试通过（58 秒），静态检查无问题。
- Android Debug APK 构建通过，Gradle 阶段 21.7 秒；iOS Debug 构建通过，Xcode 阶段 19.8 秒，覆盖安装并调试启动成功，保留已有登录与聊天。
- iOS 发布器四项范围可选择并恢复；三条本人微博完成双端只读结构核对。未发布或修改真实微博，实际权限、写后回读及跨账号可见性待验收。
- 最终审查发现的五项问题均已修复并有回归：范围缺失／矛盾、快转限制、初始置顶元数据、旧缓存覆盖范围，以及连接等待期间会话改变的最终发送守卫。
- 补充私信链接回归：先复现预览失败外跳，再覆盖加载中、接口拒绝和异常三种分支。iOS 正常客户端群聊中点击分享链接已进入应用内「微博正文」，正文与图片正常加载。
- 待办与验证边界同步至 `docs/weibo-feature-roadmap.md` 和 `docs/post-visibility-2026-11-28.md`。
