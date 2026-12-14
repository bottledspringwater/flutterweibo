# Chat System Notices Implementation Plan

> Use superpowers:executing-plans for inline implementation. Existing workspace has no Git repository; preserve in-place work.

**Goal:** 将已确认的居中透明单行系统提示应用到聊天。

**Architecture:** ChatMessage 显式保留 isNotice，沿用现有 type/sub_type/dm_type 判定；缓存可选字段兼容旧数据。ChatThread 在普通气泡前分流系统提示。

**Tech Stack:** Existing Flutter 3.50.0; no new dependency.

**Spec:** ../specs/2026-11-28-chat-system-notices-design.md

## Review focus

不能靠昵称／无头像误分类；旧缓存兼容；普通 type321 仍是用户消息；超长、多行内容单行显示且无溢出；已删除消息沿用现有删除标识及附件隐藏规则，不走活动系统提示分支。

## Task 1: 系统提示端到端展示

- [x] 添加并运行失败回归：群聊系统提示无标题／气泡、居中单行，普通同名发送者仍保留气泡；窄屏大字不溢出。
- [x] 解析与缓存保留 isNotice；旧缓存缺失时默认为 false，删除合并保留标记。覆盖缓存往返与 type321 边界。
- [x] 渲染 12px 主题小字，按系统字号缩放；透明背景居中、maxLines 1、ellipsis；不改普通消息。
- [x] 运行相关回归、全量测试、静态检查，更新 iOS 模拟器并只读检查真实群聊。

## Execution record

Approved mockup and user request authorize implementation directly; no new product decisions or dependencies. No Git checkout is present, so no worktree or commit steps apply.


Task 1: complete. 两项新增回归均已先失败后通过；相关聊天／缓存测试26项通过，全量742项通过（52秒），静态检查无问题。审查无功能问题；已修正审查指出的测试窗口约束，真实320px窗口、2倍字号的专项测试通过。未修改普通消息或删除消息原有展示规则。

iOS Debug构建、覆盖更新及启动成功，在真实群聊中实看获得标识／升级事件：无气泡、无头像／发送者、居中透明小字。普通文字、图片、链接仍使用原样式。未发送任何消息。Android未另做设备实看。
