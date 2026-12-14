# Bottom Root Tabs Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to implement the tasks below inline.

**Goal:** 底栏搜索、超话及可选订阅与首页／消息／我的一样在当前主界面切换。

**Architecture:** 在现有 ClientShell 的 IndexedStack 追加三个稳定编号的目的地，延迟创建并保留页面。各功能复用已有页面，嵌入时由主壳提供唯一顶栏；通过小型 TabPageController 绑定当前列表滚动与刷新。详情、编辑器和从内容发起的搜索仍走子页面导航。

**Tech Stack:** Flutter、material_ui、现有 RestorationMixin／AutoPagination。

**Spec:** 用户要求“底栏里的超话和搜索都是跳转页面，统一 touch and feel”；沿用 AGENTS.md 的分页与无系统安全区模糊约定。

## Constraints and review focus

- 保留已有目的地索引，避免旧恢复数据指向别的页面。
- 同一会话切回保留搜索条件、列表和位置；账号或会话变化时丢弃旧账号的数据和未完成结果。
- 不主动申请登录，不清理会话；隐藏当前入口时回到可用主页。
- 保留顶栏、抽屉与底栏偏好；不出现双顶栏、无底栏的一级页面或隐藏页自动续页。
- 小屏、系统返回、键盘收起、重复点击、热搜和搜索各分类的独立滚动都要核对。

## Task 1: 主壳与嵌入页面

- [x] 写回归：搜索／超话点击后底栏保留并选中，切回保留真实输入与位置，未访问页不请求。
- [x] 运行回归观察失败。
- [x] 新增 `lib/navigation/tab_page_controller.dart`，只负责已挂载页面的刷新和当前滚动控制器绑定。
- [x] 修改 `client_shell.dart`：追加目的地、惰性 IndexedStack、TickerMode、选中状态、恢复、抽屉和显隐回退；保留旧回调供非嵌入入口使用。
- [x] 修改 SearchPage、HotSearchFeed、SuperTopicsPage、SubscriptionsPage，使嵌入模式不重复顶栏，独立控制滚动并绑定刷新。
- [x] 修改 main.dart，为底栏构建真实页面；复用带会话校验的接口与现有数据，不 push 主目的地。
- [x] 回归：当前目的地单击回顶／双击刷新、只刷新当前页、设置隐藏和恢复、账号变更保护。
- [x] 全量 flutter test --no-pub 与 flutter analyze --no-pub；更新导航文档，记录真机验证边界。

## 实施与审查记录

主页面构建从原有 push 回调拆分；搜索、超话、订阅嵌入时使用壳顶栏。旧回调继续用于资料页等独立入口，生产底栏使用新 builder。

补充 `lib/navigation/deferred_tab_page.dart` 管理超话页面的异步初始化：等待会话就绪，保留同账号的已完成页面，取消会话过渡中的未完成构建，并隔离旧账号的晚到结果。对应测试覆盖就绪／未就绪、同账号复核、旧账号晚返回。此拆分来自最终审查发现的空结果永久缓存问题。

最终只读审查发现两项，均纳入修复：

- 超话在会话过渡期间误缓存空页面：构建生命周期回归已复现，DeferredTabPage 就绪判断与待完成请求隔离修复后通过。
- 订阅失去登录状态自动回到首页未通知上层：回归先失败，再补下一帧的首页 feed 回调，通过。

额外验证了可选入口恢复时底栏索引的临时缺失，回归先复现 `selectedIndex=-1`，再安全回退与钳制索引修复。

最终验证：全量 **506 项测试通过**，`flutter analyze --no-pub` 无问题。未进行本轮 iOS／Android 真机操作或原生构建，真实键盘、返回手势和后台回收的手感仍需设备验收。
