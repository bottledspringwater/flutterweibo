# 自动化入口与覆盖缺口

2026-12-02建立。本表是源码入口映射，**不是本轮通过报告，也不表示一个文件覆盖了关联人工用例全部步骤**。具体断言、skip条件和执行日志仍需逐次核对。测试用例见[清单](test-cases.md)。

## 宿主回归与人工条件映射

所有下列`test/`文件为L0入口，不读取生产账号；Flutter测试不会自动执行旁列的Node脚本。

| roadmap／用例 | 已有回归入口 | 仍不能由这些入口证明 |
| --- | --- | --- |
| R01；TC-001–006 | [会话](../../test/account_session_test.dart)、[登录替换](../../test/login_replacement_test.dart)、[持久化](../../test/cookie_persistence_test.dart)、[主壳恢复](../../test/client_shell_test.dart)、[启动](../../test/startup_landing_test.dart) | 真机系统回收、升级迁移、无调试器白屏与真实凭据过期 |
| R02；TC-007–010 | [评论上下文](../../test/comment_context_paging_test.dart)、[消息页](../../test/messages_page_test.dart)、[消息会话内回到刚才](../../test/messages_reading_position_test.dart)、[通知定位](../../test/notification_detail_test.dart)、[转发引用](../../test/repost_notification_preview_test.dart) | 同账号长历史和真实多源末页、通知实际楼层定位 |
| D01；TC-011–012 | [新关注 API](../../test/new_followers_api_test.dart)、[列表](../../test/new_followers_page_test.dart)、[主入口与持久化](../../test/new_followers_seen_persistence_test.dart)、[未读](../../test/unread_counts_test.dart) | 真实账号从首屏到重启的服务端计数语义与首屏排序 |
| R03；TC-015–019 | [操作](../../test/post_actions_test.dart)、[本人编辑](../../test/own_post_actions_test.dart)、[可见范围](../../test/post_visibility_actions_test.dart)、[范围缓存](../../test/post_visibility_live_cache_test.dart)、[关注](../../test/follow_actions_test.dart) | 真正发布／关系写入、会员权限和跨关系账号可见性 |
| R04；TC-013–014 | [来源](../../test/subscriptions_api_test.dart)、[合并](../../test/subscription_feed_test.dart)、[逐帧页面](../../test/subscriptions_page_test.dart)、[存储](../../test/subscription_store_test.dart) | 成员确认新版本的真实闪现、大名单网络耗时 |
| R05；TC-020–024 | [草稿](../../test/chat_draft_store_test.dart)、[图片发送](../../test/chat_photo_composer_test.dart)、[附件](../../test/chat_file_attachment_test.dart)、[远端目录](../../test/chat_remote_api_test.dart)、[聊天页](../../test/chat_pages_test.dart)、[群UI](../../test/chat_completion_ui_test.dart) | 真实文件交付、真机重启草稿及各群管理权限 |
| R06；TC-027–031、061 | [导出鉴权](../../test/private_media_export_test.dart)、[私有下载](../../test/media_saver_private_test.dart)、[实况租约](../../test/media_saver_test.dart)、[类型](../../test/live_photo_type_test.dart)、[角标提示](../../test/live_photo_indicator_test.dart)、[分享内容](../../test/share_content_test.dart)、[视频归属与去重](../../test/post_video_data_test.dart) | 真机相册、系统面板及接收应用实际导入／播放 |
| R07；TC-033–034 | [清单](../../test/feed/stream_manifest_test.dart)、[下载](../../test/feed/stream_downloader_test.dart)、[传输](../../test/feed/stream_transfer_test.dart)、[真实宿主合并](../../test/stream_muxer_fixture_test.dart)、[导出](../../test/stream_media_export_test.dart) | 真实微博清单及系统交付。宿主合并需设置FFmpeg／FFprobe，否则该部分会跳过 |
| R08；TC-035–037 | [摘要](../../test/official_preferences_test.dart)、[屏蔽](../../test/official_blocking_test.dart)、[屏蔽UI](../../test/official_blocking_page_test.dart)、[资料](../../test/official_profile_test.dart)、[资料UI](../../test/official_profile_page_test.dart)、[开页只读](../../test/official_settings_navigation_test.dart) | 官网同账号实际返回、真实保存限制及写后回读 |
| R09；TC-039–041 | [调度](../../test/notification_scheduler_test.dart)、[执行](../../test/notification_background_runner_test.dart)、[去重／竞争](../../test/notification_sync_test.dart)、[历史](../../test/background_check_store_test.dart)、[点击](../../test/notification_navigation_test.dart) | 系统自然唤醒、锁屏凭据和通知中心实际展示 |
| R10；TC-038 | [官网偏好](../../test/weibo_notification_preferences_test.dart)、[显示模式](../../test/weibo_notification_display_test.dart) | 官网同账号混合数字／红点及关注人与其他人真实未读来源 |
| R11；TC-042 | [数据库](../../test/offline_database_test.dart)、[媒体配额](../../test/media_cache_test.dart)、[离线管理](../../test/offline_library_test.dart)、[主页缓存](../../test/profile_cache_test.dart) | 真实旧版迁移、低空间、断网冷启动和长时间淘汰 |
| R12；TC-043–044 | [时间线返回](../../test/reading_return_test.dart)、[阅读存储与续读](../../test/reading_test.dart)、[消息回到刚才与排除](../../test/messages_reading_position_test.dart)、[详情无回到刚才](../../test/detail_reading_and_own_history_test.dart)、[主页位置](../../test/profile_reading_test.dart)、[位置存储](../../test/profile_reading_store_test.dart) | 媒体改变高度后的真机手感、缓存淘汰及覆盖升级 |
| R13；TC-045–046 | [首页目录](../../test/home_boards_test.dart)、[搜索](../../test/search_page_test.dart)、[个人主页结构与吸顶](../../test/profile_page_test.dart)、[栏目发现](../../test/profile_section_discovery_test.dart)、[栏目页](../../test/profile_dynamic_sections_page_test.dart)、[头图](../../test/profile_cover_slideshow_test.dart)、[站点allowlist](../../test/weibo_transport_test.dart) | 真实账号动态非空栏目、复杂专辑、搜索组合、多头图 |
| R14；TC-047–048 | [超话API](../../test/supertopic_api_test.dart)、[页面分页](../../test/supertopics_page_test.dart)、[操作](../../test/supertopic_actions_test.dart) | 当前非空公告／规则及真实关注／签到／发布 |
| R15；TC-049–050 | [过滤](../../test/filter_surfaces_test.dart)、[黑名单](../../test/blocked_users_page_test.dart)、[提及](../../test/mention_links_test.dart)、[昵称解析](../../test/mention_profile_page_test.dart) | 双方真实限制、改名同名与跨端原始文本差异 |
| R16；TC-032、051 | [媒体手势](../../test/media_viewer_touch_test.dart)、[播放冲突](../../test/media_viewer_playback_touch_test.dart)、[编辑器布局](../../test/interaction_composer_layout_test.dart)、[长图](../../test/post_image_crop_test.dart)、[正文](../../test/post_card_test.dart) | 真机键盘、横屏、实际拼图与系统图片选择器 |
| R17、D02；TC-052–053 | [诊断归档](../../test/native_diagnostics_test.dart)、[报告](../../test/diagnostic_report_page_test.dart)、[Android核心](../../android/tools/test_native_diagnostics.sh)、[iOS核心](../../ios/NativeDiagnosticsTests/main.swift)、[Android arm64 离线 Dart 符号还原](../../tool/verify_symbolication.sh) | 真机系统 ANR／MetricKit 投递、正式签名、iOS dSYM 实际还原、覆盖升级及能耗 |
| R18；TC-054–056 | [身份](../../test/user_identity_test.dart)、[显示开关](../../test/identity_display_settings_test.dart)、[置顶](../../test/post_pin_actions_test.dart)、[标签](../../test/favorite_tags_controller_test.dart)、[标签页](../../test/account_library_tags_page_test.dart) | 真实等级／置顶权限／非空自定义标签长分页 |
| R19；TC-057–059 | [主壳](../../test/client_shell_test.dart)、[glass手势](../../test/glass_bottom_navigation_test.dart)、[回顶通道](../../test/status_bar_scroll_to_top_test.dart)、[主题](../../test/app_theme_test.dart) | 真实时钟点按、最终配色截图、Profile／Release帧率和能耗。主题偏好测试不等于新灰阶已做像素或真机验收 |
| R20；TC-025–026 | [客服状态机](../../test/customer_service_chat_test.dart) | 本轮正常入口／系统生命周期及批准发送后的真实同步 |
| D03；TC-060 | [ARB 引用审计](../../tool/audit_arb_references.py)、[本地化](../../test/localization_test.dart)、[Node诊断桥接](../../test/login_diagnostics_js_test.cjs)、[Node登录状态](../../test/login_status_js_test.cjs) | 所有真实权限及错误界面，Node 测试独立执行 |

## 设备探针分级

不得直接运行整个`integration_test/`目录。先读源码，核对网络／存储／写入／默认skip和包名；脚本注释中的`--no-uninstall`不足以保证原数据安全。

| 类型 | 可参考入口 | 执行条件 |
| --- | --- | --- |
| 合成、无账号 | [流式合并](../../integration_test/stream_mux_live_test.dart)、[实况准备](../../integration_test/live_photo_prepare_test.dart) | 使用[隔离运行器](../../tool/run_synthetic_l1_probes.sh)限定的两项入口，读取[双端运行记录](runs/2026-12-03-l1-synthetic.md)核对结果 |
| 合成存储冷启动 | [Cookie冷重启](../../integration_test/secure_cookie_restart_test.dart) | 独立包／测试存储；seed与restore两阶段、设备冷启动；不当作生产登录恢复已通过 |
| 已有账号只读候选 | [订阅来源](../../integration_test/subscription_sources_live_test.dart)、[超话](../../integration_test/supertopic_read_live_test.dart)、[范围预检](../../integration_test/post_visibility_probe_test.dart) | 先复核源码并指定样本；账号读取仍可能更新缓存，不能用无账号独立包冒充真实会话成功 |
| 客服缓存保护 | [缓存开页验收](../../integration_test/customer_service_cache_only_test.dart) | 显式设备验收请求及ALLOW_EXISTING_SERVICE_CACHE_CHECK开关；需真实Home／恢复；不能仅看到resumed日志就算通过 |
| 有已证实副作用 | [客服候选历史](../../integration_test/customer_service_history_probe_test.dart) | 默认不运行，不纳入常规批次；即使启用旗标也需具体授权，不因本次建清单而触发 |
| 其余旧探针 | `integration_test/`其余文件 | 未逐个评审为默认安全，不加入批量启动器；不能从文件名“readonly”推导无副作用 |

## 自动化建设进度

1. **隔离运行器已验证**。从独立副本构建、核对实际包名、白名单仅允许两个合成探针。退出时清理临时包、核对正常包安装和数据容器标识、验证原构建配置的 SHA-256。
2. **D01 跨重启已做本地回归**。覆盖计数 3→1→2、3→0→1、首屏同计数更替、主入口成功／失败、会话切换和退出。后续在真实非零样本核对协议。
3. **可控故障注入已加入 L0**。覆盖评论／点赞部分源超时、发布／评论／资料写入超时、离线媒体提交失败、系统分享回调成功或失败。[故障测试](../../test/fault_injection_resilience_test.dart)
4. **设备证据汇总待扩展**。继续在各运行记录填入生命周期事件、逐页新增、陌生作者帧数、媒体哈希和通知阶段。L1 已保存 Flutter 事件流并和正常安装保护校验关联。
5. **发行验证**。Android arm64 发行包已验证 Dart 分离符号和 R8 映射产出，iOS 发行工具可用。正式签名、iOS dSYM 实际还原、同签名升级和性能基线待验收。[本轮符号证据](runs/evidence/2026-12-03-stage-e/symbolication.txt)
