# 微博客户端现行运行时接口契约

> 本文档提炼自 `v1.18`（2026-12-10）现行源码与小米真机 `R49THMXWK76HY5QS` 只读体检实证，替代零散翻阅 2026-10～11 月早期静态抓包笔记。完整接口清单、白名单核对与最近真机实测结果见 [interfaces.md](interfaces.md)。

---

## 一、四域 Cookie 与鉴权隔离契约

客户端按站点作用域严格隔离请求头、Cookie 域和身份校验，不混用、不跨站转发凭证：

| 站点域 | 承载功能 | Cookie / 鉴权来源 | 身份与防串号校验 | 传输实现 |
| --- | --- | --- | --- | --- |
| `m.weibo.cn` | 信息流、正文、转发/点赞、评论热流、消息、私信列表、全局搜索 | 移动端会话（`WebSession(site: mobile)`，`MWeibo-Pwa: 1`） | `/api/config` 核对 `login == true && uid` | [WeiboTransport](../../lib/session/weibo_transport.dart) |
| `weibo.com` | 桌面时间流/分组、桌面评论时间排序、官方设置与过滤词、表情目录、超话桌面分页、微博直播 | 桌面端会话（`WebSession(site: desktop)` + `X-XSRF-TOKEN`） | `/ajax/statuses/config?type=uid`（`loginUid`）校验同号 | [WeiboTransport](../../lib/session/weibo_transport.dart) |
| `s.weibo.com` | 高级搜索（带类型/内容/起止时间筛选 HTML） | 复用桌面端 Cookie（`Referer: https://s.weibo.com/`） | `401`/`403` 或重定向 `passport.weibo.com` 判为 `needsSession` | [WeiboTransport.getSearchHtml](../../lib/session/weibo_transport.dart) |
| `api.weibo.com` | 私信与群聊远端管理/消息/文件上传（`/webim/*`） | 独立 `WebView` 原生 Cookie 罐（`SUB` + 域匹配），需先核对 `uid` | 每次操作前后 `_guard` 校验账号、`generation` 与 Cookie 指纹；身份走 `/webim/query_primary_info.json` | [WebImTransport](../../lib/messages/webim_transport.dart) |

---

## 二、限流、风控与前后台调度契约

为避免触发微博风控或因冷却误伤前台，传输层实行统一队列与退避协议（[WeiboTransport](../../lib/session/weibo_transport.dart)）：

1. **并发与间距**：同一会话最多 **2** 个并发请求；优先出队 `_foregroundWaiters`（间隔 **50ms**），再出队 `_backgroundWaiters`（间隔 **150ms**）。
2. **冷却机制与风控判定**：
   - 触发 `{403, 418, 429, 432}` 或 JSON `errno`/`error_code` 在 `{418, 429, 432, 100005, 100006, 20003}`，或 `200` 返回非 JSON 的 HTML 登录/校验页时，触发分段冷却：`[2s, 5s, 10s, 20s]`（连续成功时清零）。
   - 单次请求内先 `waitForCooldown` 再 `acquire`，去重记数防止并发/重试重复抬高冷却档位。
   - 带 `background: true` 的静默任务在冷却期内直接快速失败（`rateLimited: true`），不阻塞、不抢占前台队列。
3. **身份与低频缓存**：
   - 单飞去重（`_inFlight`）：同会话同 URI 并发共享响应；
   - 身份结果（`mobile:config` / `desktop:uid`）仅在明确有效时缓存 **5 分钟**（失败或无效结果绝不写入长缓存）；
   - 官方过滤词分页严格上限 **5 页**、本地缓存 **6 小时**；官方通知偏好缓存 **6 小时**；消息前台自动同步节流 **90 秒**；搜索输入防抖 **450ms** 且保护中文输入法组字。
4. **后台任务安全边界**（[notification_background_runner.dart](../../lib/messages/notifications/notification_background_runner.dart)、[notification_scheduler.dart](../../lib/messages/notifications/notification_scheduler.dart)、[AppDelegate.swift](../../ios/Runner/AppDelegate.swift)）：
   - 后台遇到 WAF / `403` / 限流时走退避重调度，仅在明确未限流的 `needsSession`（`401`/`ok:-100`）时停止周期检查；
   - Android WorkManager 移除 `requiresBatteryNotLow` 限制，首次延迟 5 分钟；iOS 在提交 `BGAppRefreshTaskRequest` 前检查已有挂起任务避免反复推迟 `earliestBeginDate`。

---

## 三、已实证的线上特殊响应契约

以下规则均在真实设备上踩坑实证，不能按标准 HTTP/REST 惯例猜测：

1. **搜索末尾空态**（[search_api.dart](../../lib/search/search_api.dart)）：
   - `m.weibo.cn/api/container/getIndex` 在搜索最后一页会返回 `{"ok": 0, "msg": "这里还没有内容", "data": {"cards": []}}`；仅在无 `url`、无登录错误、且 `cards` 为空数组时视为无更多内容。
2. **详情转发 / 点赞列表空态**（[post_detail_api.dart](../../lib/detail/post_detail_api.dart)）：
   - 0 转发或 0 赞帖子调用 `m.weibo.cn/api/statuses/repostTimeline` 或 `/api/attitudes/show` 时可能返回 `ok: 0`（如 `"这里还没有内容"` / `"还没有人转发"`）。已知若 `msg` 为空或非白名单文案，`emptyRepostsControl` 在 2026-12-10 真机探针仍出现 `weiboCode=0 · invalidResponse`，后续需补齐零转发空态实证兼容。
3. **详情桌面评论按时间排序（`order: time`）**（[post_detail_api.dart](../../lib/detail/post_detail_api.dart)）：
   - 官网 `weibo.com/ajax/statuses/buildComments` 仅在非空评论时通常下发 `filter_group`（含 `flow=1`）；0 评论帖不返回 `filter_group` 且 `data: [], max_id: 0`，客户端必须将其识别为正常空列表，若 `data` 非空但缺少 `filter_group` 则回退 `flow=1`。
4. **通知双源合并与真空箱**（[messages_api.dart](../../lib/messages/messages_api.dart)）：
   - 某通知分类（如发出的评论 `/message/myCmt`、@我的评论 `/message/mentionsCmt`）真实 0 条时，移动端稳定返回 `{"ok": 1, "data": false}`；只有当第 1 页桌面端同源接口也明确返回 `ok: 1` 且空数组 `hasMore: false` 时，才确认为真实空箱，避免把单端真实失败伪装成无消息。
5. **群聊未读与 `remind/unread`**（[notification_unread_reader.dart](../../lib/messages/notifications/notification_unread_reader.dart)）：
   - `m.weibo.cn/api/remind/unread` 在部分账号下不返回群聊未读字段；启用群聊提醒且 `group` 缺失时，只读聚合 `/message/msglist?page=1` 作为兜底。
6. **桌面端关注分组编辑与成员归属契约**（提取自桌面端官方构建 `index-Xve1TSN5.js`，实现于 [weibo_transport.dart](../../lib/session/weibo_transport.dart)、[follow_groups.dart](../../lib/profile/follow_groups.dart)）：
   - 所有桌面端关注分组写入均先通过 `/ajax/statuses/config?type=uid` 核对桌面端同号身份，并在发包前 `beforeSend` 校验当前账号会话未切换：
   - `GET weibo.com/ajax/profile/getGroups`（`showBilateral=1` 或 `target_uid=<uid>&filterType=system`；不传 `hasRecom=true` 以免混入 `idstr:"0"` 合成项）：返回 `data.lists[]`（`idstr`、`name`、`mode`: `"system"`/`"public"`/`"private"`、`member_count`、`exist`）。
   - `GET weibo.com/ajax/profile/getGroupList?uid=<uid>`：返回用户当前所属自定义分组 `data: [{idstr, ...}]`。
   - `POST weibo.com/ajax/profile/createGroup`（JSON `{"name": "<1..8字>", "isOpen": <bool>}`）：`ok > 0` 返回新建分组。
   - `POST weibo.com/ajax/profile/updateGroup`（JSON `{"list_id": "<idstr>", "name": "<1..8字>", "isOpen": <bool>}`）：`ok > 0`。
   - `POST weibo.com/ajax/profile/destroyGroup`（JSON `{"list_id": "<idstr>"}`）：`ok > 0`（仅删除分组，不取消关注）。
   - `POST weibo.com/ajax/profile/updateGroupOrder`（JSON `{"list_ids": "<systemIds...,customIds...>"}`）：必须将系统分组 ID 保留在最前且排除 `"more"`，`ok > 0`。
   - `POST weibo.com/ajax/profile/setGroup`（JSON `{"uids": "<comma-uids>", "list_ids": "<comma-target>", "list_name": "", "origin_list_ids": "<comma-origin>"}`）：服务端按 `list_ids` 与 `origin_list_ids` 差集更新成员；需同时校验 `ok > 0 && data.result == true`。
   - 特别关注读写：`POST weibo.com/ajax/friendships/specialAdd` / `specialDestory`（form `touid=<uid>`，校验 `ok > 0 && result == true`），状态读取走 `GET weibo.com/ajax/profile/info?uid=<uid>` 的 `data.user.special_follow`。

---

## 四、脱敏诊断分级契约

所有核心网络与页面已接入统一错误分级与脱敏标签（`FeedException.diagnosticTag` / [DiagnosticLog](../../lib/diagnostics/diagnostic_log.dart)）：
- 对用户区分：`network` / `timeout` / `rateLimited` / `wafChallenge` / `sessionExpired` / `serverError` / `parseError` / `invalidResponse`；
- 对排查仅记录脱敏路径（如 `/ajax/profile/:id`）、HTTP 状态、微博 `ok`/`errno`、`reason`、`stage` 与 Dart `runtimeType`，严禁记录 UID、Cookie、query 参数与正文。

---

## 五、如何复验与更新接口台账

在连接已登录真机（注意保留 `--no-uninstall`）后依次执行：

```bash
# 1. 真机低频只读全接口体检（1.5s 节流 + 连续 3 次限流自动熔断）
flutter test integration_test/all_endpoints_health_probe_test.dart \
  -d <device_id> --no-uninstall --no-pub

# 2. 将体检输出提取到 docs/testing/runs/evidence/ 并重建接口台账
python3 tool/interface_inventory.py \
  --source lib \
  --probe-log docs/testing/runs/evidence/2026-12-10-live-health-probe.jsonl \
  --probe-date 2026-12-10 \
  --output docs/interfaces
```
