# 官方设置与 Live Photo Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox syntax for tracking.

**Goal:** 完成 Live Photo 配对分享及官方设置扩展。用户明确取消发布，不再要求注册或追查发布协议。
**Architecture:** 认证传输、账号代次缓存和设置页复用已有实现；媒体配对复用原生封装。不同模块独立实现后统一接线与验证。
**Tech Stack:** Flutter/Dart、Android Kotlin、iOS Swift、现有安全存储与 WebView。
**Spec:** ../specs/2026-12-02-official-settings-livephoto-design.md

## Global Constraints
- 不读取或输出登录凭据，不对未指定对象发送真实内容。
- 官网调查只用 Codex 内置浏览器；已保存官网源码可作协议来源并注明版本边界。
- 简短中英文；不新增底部安全区模糊；只在打开或手动操作时读取设置。

## Review Focus
- 换号／会话代次变化后旧结果与写请求不得跨账号。
- 未知隐私值不能显示为公开／关闭，官方关键词不默认永久有效。
- 配对分享必须保留真实元数据且临时文件在系统交付结束前可用。
- 读取不得自动写设置；写入失败保留输入，结果未确认不能自动重试。
- 分页短列表、重复页、删除后回读及取消回调保持一致。

## Tasks
- [x] 隐私／水印：模型、账号缓存、摘要页面及未知字段测试（official_preferences agent）。
- [x] 官方屏蔽：目录、分页、确认解除与写后回读（official_blocking agent）。
- [x] Live Photo：两端配对文件交付、鉴权／取消测试；发布已按用户决定取消（livephoto_completion agent）。
- [x] 根代理：资料编辑、设置入口、传输 allowlist、账号生命周期接线。
- [x] 独立审查、全量回归、静态检查、双端构建及受控模拟器验证；同步项目与待办。

## 完成证据

- 全量 Flutter 1,169项通过；全项目 analyze 无问题。
- Android／iOS 独立模拟器合成配对各1项通过；未写相册或对外发送。
- 正常 Android Debug APK、iOS Simulator Debug 构建通过，包名恢复。
- 独立审查发现的 typed JSON、跨页删除确认及失败输入保留问题均已修复并回归。
- 真实账号修改和接收应用配对导入仍列为待验收。发布已按用户决定取消，不作为剩余阻塞。
