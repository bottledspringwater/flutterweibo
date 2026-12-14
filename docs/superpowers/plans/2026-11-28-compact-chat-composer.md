# Compact Chat Composer Implementation Plan

**Goal:** 将用户选定的紧凑单行草稿应用到私信与群聊。
**Architecture:** ChatComposer只负责输入栏布局和附件菜单；ChatThread继续持有控制器、草稿、附件与发送状态。
**Tech Stack:** Flutter3.50、现有material_ui／EmojiPickerButton／ARB，无新依赖。
**Spec:** ../specs/2026-11-28-compact-chat-composer-design.md

- [x] 1. 回归附件菜单选择、禁用状态和320px大字号布局，先确认缺少组件。
- [x] 2. 实现组件并接入ChatThread，更新选图测试入口，保留发送／草稿生命周期回归。
- [x] 3. 完整回归、静态检查及iOS模拟器实看，更新验证记录。

无Git仓库，原地保存；不发送真实测试消息。

专项23项通过：附件菜单、320px两倍字号、多行向上扩展、禁用状态、原有选图／发送失败保留、草稿竞争、账号切换和表情插入。

最终全量846项通过（58秒），静态检查无问题（4.1秒）；iOS Debug构建26.0秒，保留现有登录并实看圆角单行输入栏、框内表情、独立发送键及“照片／文件”菜单，取消菜单返回会话，未实际选取附件或发送消息。发送、选图、失败保留和账号变化由本轮回归覆盖；Android实际键盘和真机手感仍待验收。本轮无原生代码或依赖变更，未另做Android构建。

实现入口：[输入栏](../../../lib/messages/chat_composer.dart)、[聊天页](../../../lib/messages/chat_pages.dart)、[布局回归](../../../test/chat_composer_test.dart)。
