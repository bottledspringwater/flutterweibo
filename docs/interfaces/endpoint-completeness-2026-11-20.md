# 桌面与移动微博接口完整度调查

调查日期为 2026-11-20。通知与个人资料实测复用 iPhone Air／iOS 27 模拟器中本应用保存的两站会话。开始时独立读取移动 `/api/config` 和桌面 `/ajax/statuses/config?type=uid`，核对为同账号，结束后再次核对稳定。Brave 账号未参与比较。采用只读 GET，未重新登录或清理登录状态。

## 消息通知实测

先各读两页，发现页长不同。随后补做移动最多四页、桌面最多两页的比较，以下按第二轮去重记录数统计。页数上限以内的集合重合不证明全历史已读完。HTTP 200、业务成功、数组有效性与记录数分别记录。

| 功能 | 移动接口 | 桌面接口 | 移动／桌面／重合记录 | 同记录字段比较与结论 |
| --- | --- | --- | --- | --- |
| 收到的评论 | `/message/cmt` | `/ajax/message/cmt` | 35／35／35 | 两端均有正文、作者、时间、原帖和根评论标识。35 条匹配记录中，桌面 20 条有 `reply_comment.id`，移动 0 条；桌面 33 条有 `url_objects`，移动 0 条。当前样本桌面回复上下文更丰富。 |
| 发出的评论 | `/message/myCmt` | `/ajax/message/myCmt` | 40／40／40 | 桌面 9 条有 `reply_comment.id`、38 条有 `url_objects`，移动均为 0；移动 2 条带 `pics` 字段，桌面对应记录没有该字段。字段存在性尚不能替代图片下载验收。两端有互补价值。 |
| @我的微博 | `/message/mentionsAt` | `/ajax/statuses/mentions` | 40／40／40 | 当前样本记录集合、`pic_ids` 与转发对象字段均存在。桌面 `text` 原始字符串较长，可能受 HTML 包装影响；本轮未比较渲染后的全文，不能据长度判定正文更全。该类别包含提及，不能据此认定覆盖全部转发通知。 |
| @我的评论 | `/message/mentionsCmt` | `/ajax/comments/mentions` | 1／1／1 | 样本相同；桌面额外有 `url_objects`。移动下一页返回 `data=false`，应记录为不可解析响应，不能单凭它确认真实末页。单条样本范围有限。 |
| 收到的赞 | `/message/attitude` | `/ajax/message/attitudes` | 40／40／30 | 移动 40 条均带微博对象；桌面 30 条带微博对象、10 条带评论对象。桌面覆盖了本移动样本未见的评论赞；移动样本另外 10 条可能处于更早的历史范围，尚未对齐时间边界。保持两端合并与去重有依据。 |

当前已匹配消息的正文、昵称、头像和时间字段存在性无缺失。`text` 包含 HTML，字符长度、字段数量与语义完整度应分别评价。没有比较全部历史、会员与受限内容所有分支，也没有验证关注人／原创筛选的移动端参数。

## 个人资料实测

移动 `/api/container/getIndex?type=uid&value=...` 与桌面 `/ajax/profile/info?uid=...` 均返回昵称、粉丝和微博数。关注数在移动为 `follow_count`，桌面为 `friends_count`。本样本只有桌面返回 `status_total_counter.total_cnt`，适合补充主页转评赞总数。当前 `ProfileApi.fetchEngagement` 已使用这个桌面字段。

## 相同帖子实测

额外从当前桌面最新微博首屏选两个帖子，使用相同 ID 请求移动 `/statuses/show` 与桌面 `/ajax/statuses/show?isGetLongText=true`。四次请求均返回 HTTP 200，返回帖子 ID 与请求一致。

- 第一个是带转发对象的短帖，两端 `text` 长度均为 4，并有转发对象与互动计数；桌面额外有 `text_raw`。
- 第二个帖子移动端带 `pics` 和 `page_info`；桌面带 `pic_infos` 与 `text_raw`，本次没有 `page_info`。图片对象的表达格式不同。移动与桌面原始 `text` 长度分别为 1286 与 703，未去除 HTML 后比较，无法据此判断用户可读正文的长短。
- 两帖的移动热度评论与桌面 `buildComments` 各读一次。第一帖两端均解析到零条，探针未记录该评论响应的业务码，未判定为有效空列表；第二帖均解析到 20 条，其中各 6 条带内嵌回复，各 20 条有回复数字段。本次没有核对评论 ID 集合，也没有展开回复或续页，不能判定两端全量评论覆盖等价。

这两个样本支持按字段适配两端的做法，仍需长正文、带评论图片、受限帖子等样本，才能决定详情的完整字段合并策略。

## 当前来源策略与后续修正

- `MessagesApi._discover` 初次请求两端，首个非空响应返回；`_fetch` 记住来源并在空或失败时回退。它能解决一端不可用，但字段质量没有参与选择。
- 点赞由 `_fetchLikes` 合并两端，保留各自游标，并按目标与操作者去重。本轮数据支持继续保持该覆盖方式。
- 普通评论通知应保留可靠的两端读取，并在同一消息 ID 匹配时考虑补齐回复对象、链接元数据与媒体。优先验证完整字段的归一化规则及服务端删除／权限变化，避免旧快照掩盖新状态。
- 续页游标保持来源和分类绑定。跨源回退从另一源首屏开始时，不能把重复首屏视为完整续页或末尾证据。

这些是本轮调查结论及待办，本轮没有修改生产来源选择逻辑。

### 2026-12-02 评论通知双端互补合并

- 收到、发出及 @我的评论分别读取表中同语义的移动和桌面来源。同条评论优先采用桌面被回复评论、提及链接、根评论标识、`url_objects` 和一致的原帖上下文，补齐移动 `pics`、表情与身份。链接对象保留短链、展开链接和媒体字段，并随通知缓存。
- 两类关注人评论只采用带 `filter_by_author=1` 的桌面结果，续页游标绑定筛选分类。两端分页各自推进，移动 `data: false` 按不可解析响应处理。另一端仍可返回有效条目，失败来源保留原位置。恢复的桌面首屏不作为移动续页已读完的证据。
- 明确的评论删除及原帖删除或不可见状态优先，旧快照不能恢复条目操作。未删除的评论在单端缺字段时保留已确认的互补数据。本轮采用模拟响应验证，线上样本沿用上文调查。[专项测试](../../test/messages_comment_dual_merge_test.dart)

## 其他同功能接口的证据边界

| 功能 | 两端来源 | 当前可判定范围 |
| --- | --- | --- |
| 微博正文与长正文 | 移动 `/statuses/show`＋`/statuses/extend`；桌面 `/ajax/statuses/show`＋`/ajax/statuses/longtext` | 本轮已对照两个相同帖子，字段结构互补；长正文与受限内容分支待验收。详情当前主要读移动端。 |
| 帖子评论与楼中楼 | 移动 `/comments/hotflow`、`/comments/hotFlowChild`；桌面 `/ajax/statuses/buildComments` | 本轮两个帖子首屏数量与内嵌回复计数相同，ID 集合、展开与续页未对齐；首屏条数不能证明完整度。当前热度走移动、时间走桌面，回复走移动。 |
| 关注信息流 | 移动 `/feed/friends`；桌面 `/ajax/feed/unreadfriendstimeline` 与 `/ajax/feed/friendstimeline` | 普通关注与最新微博的排序语义分别核对；不能用两种排名输出的差集判断漏帖。现有最新微博依赖桌面。 |
| 收藏、我的点赞 | 移动快捷容器；桌面 `/ajax/favorites/all_fav`、`/ajax/statuses/likelist` | App 已接桌面。移动快捷入口存在不等于已验证对应列表能完整读取。 |
| 搜索 | 移动 `/api/container/getIndex`；桌面 `/ajax/search/all`、`/ajax/statuses/search`、`/ajax/profile/searchblog`，以及 `s.weibo.com` HTML | 全站、关注内、个人主页内搜索的范围不同；同词、筛选和分页对齐后才能比较。 |
| 私信与群聊 | 移动 `/message/msglist`、`/api/chat/list`、`/api/groupchat/list`；桌面 WebIM 为独立服务 | App 当前以移动接口实现；桌面协议尚未做同会话历史集合对照。 |
| 超话 | 移动 `100808...` 容器与子容器；桌面相应网页 | 历史移动实测确认元数据、筛选和续页；独立超话 App 页面尚未接入。本轮未复验跨端超话完整度。 |

上表中的历史来源参见 [前端调用链](frontend-trace-2026-10-09.md) 和 [移动超话验证](mobile-h5-supertopic-2026-11-14.md)。其余尚缺同对象对照的模块列入计划，不能外推消息接口的结论。

## 复现与环境

探针为 `integration_test/endpoint_completeness_probe_test.dart`，每类移动最多四页、桌面最多两页，只输出固定字段、计数及集合交集。另有正文对照探针 `endpoint_content_probe_test.dart`。运行必须传 `--no-uninstall --no-pub` 并使用项目一致的 Flutter SDK。

原开发目录的依赖缓存指向迁移 SDK，默认终端 Flutter 为另一 SDK，导致首轮编译失败。依赖配置曾重新生成，之后发现共享目录的 SDK 路径再次不一致。本轮改在 `work/interface-completeness-project` 诊断副本中使用 `work/flutter-migration/flutter/bin/flutter` 执行；原应用代码保持一致，应用标识保持一致，安装不卸载。该环境差异已列入 P0。

[脱敏机器证据](endpoint-completeness-2026-11-20.json) · [后续计划](../weibo-feature-roadmap.md)

调查结束后恢复普通 App 时，CoreSimulator 将 iOS 27 运行时标记为不可用，提示 runtime profile not found 和 Malformed bundle。此前两轮通知及一轮正文探针已完成并保留证据；普通应用重新启动暂受该运行时故障阻挡。未删除设备数据或登录状态。

最终静态分析无问题，普通入口 lib/main.dart 的 iOS 模拟器 Debug 构建成功。正常应用产物位于 build/ios/iphonesimulator/Runner.app，普通 App 的重新启动仍受 iOS 27 运行时不可用影响。
