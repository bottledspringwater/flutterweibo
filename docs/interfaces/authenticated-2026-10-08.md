# 登录后接口读取测试

测试时间（Asia/Shanghai）：移动端 2026-10-08 08:18:09；桌面端 2026-10-08 08:32:29。分别沿用 Brave 已有的两个微博网页会话。

**移动端：18 次请求、14 个不同路径。所有请求均返回 HTTP 200、JSON 与业务 `ok=1`，并取得预期数据。**

| 功能 | 域名 | 接口路径 | 方法 | 查询参数名 | HTTP / ok | 本次实际结果 |
|---|---|---|---|---|---|---|
| 登录身份 | m.weibo.cn | `/api/config` | GET | — | 200 / 1 | 已确认登录 |
| 频道配置 | m.weibo.cn | `/api/config/list` | GET | — | 200 / 1 | 11 个频道 |
| 关注信息流 | m.weibo.cn | `/feed/friends` | GET | — | 200 / 1 | 20 条微博；返回分页字段 |
| 评论相关消息 | m.weibo.cn | `/message/cmt` | GET | page | 200 / 1 | 9 条原始消息记录 |
| @相关消息 | m.weibo.cn | `/message/mentionsAt` | GET | page | 200 / 1 | 10 条原始记录；未判定其中的转发数量 |
| 点赞消息 | m.weibo.cn | `/message/attitude` | GET | page | 200 / 1 | 10 条原始消息记录 |
| 未读数量 | m.weibo.cn | `/api/remind/unread` | GET | — | 200 / 1 | 返回有效计数字段 |
| 当前账号资料 | m.weibo.cn | `/api/container/getIndex` | GET | type、value | 200 / 1 | 资料身份匹配；含昵称、粉丝数、关注数、微博数 |
| 当前账号微博 | m.weibo.cn | `/api/container/getIndex` | GET | containerid、openApp、type、value | 200 / 1 | 11 条微博 |
| 推荐信息流 | m.weibo.cn | `/api/container/getIndex` | GET | containerid、openApp | 200 / 1 | 14 条微博 |
| 热点信息流 | m.weibo.cn | `/api/feed/trendtop` | GET | containerid | 200 / 1 | 19 条微博 |
| 正文搜索 | m.weibo.cn | `/api/container/getIndex` | GET | containerid、page、page_type | 200 / 1 | 15 条微博；搜索词为“微博” |
| 用户搜索 | m.weibo.cn | `/api/container/getIndex` | GET | containerid、page、page_type | 200 / 1 | 2 张顶层结果卡片；不是用户人数 |
| 帖子详情 | m.weibo.cn | `/statuses/show` | GET | id | 200 / 1 | 返回的帖子 ID 匹配请求样本 |
| 帖子长正文 | m.weibo.cn | `/statuses/extend` | GET | id | 200 / 1 | 正文字符串长度为 767 |
| 帖子评论列表 | m.weibo.cn | `/api/comments/show` | GET | id、page | 200 / 1 | 样本帖子的第一页：8 条 |
| 帖子转发列表 | m.weibo.cn | `/api/statuses/repostTimeline` | GET | id、page | 200 / 1 | 样本帖子的第一页：10 条 |
| 帖子点赞列表 | m.weibo.cn | `/api/attitudes/show` | GET | id、page | 200 / 1 | 样本帖子的第一页：50 条 |

## 验证范围

- 表格依据本聊天中实际捕获的脱敏控制台结果；不是把静态发现的地址标记为通过。
- 消息和列表的数量是该次响应的原始条目数，不是未读数量或完整总量。未验证下一页。
- `mentionsAt` 是 @相关消息入口，不能将全部返回记录计作转发通知。
- 正文和帖子转评赞列表使用从关注流中选出的一个帖子样本；不能据此推断所有可见范围的帖子都可读取。
- 本轮执行 GET 读取；没有执行发帖、转发、评论、点赞或取消点赞写入请求。
- 浏览器会话下可读取，不代表 Flutter 传输层已通过同样的验证，也不证明这些接口必须登录才能使用。
- 报告保留地址、参数名、状态与数量，不保存 Cookie、令牌、账号或帖子 ID、微博及消息正文。

## 桌面端

**桌面端：10 次只读请求、8 个不同路径，完成 9 个读取案例。全部返回 HTTP 200、JSON 与业务 `ok=1`。身份、两种关注流、三种消息入口及个人资料均返回预期字段。**

| 功能 | 域名 | 接口路径 | 方法 | 查询参数名 | HTTP / ok | 本次实际结果 |
|---|---|---|---|---|---|---|
| 站点配置 | weibo.com | `/ajax/config/get_config` | GET | — | 200 / 1 | data 只含 ab_test；不能据此判定是否登录 |
| 身份核对（带 loginUid） | weibo.com | `/ajax/statuses/config` | GET | loginUid、type | 200 / 1 | 返回身份与网页个人主页入口匹配 |
| 最新微博 | weibo.com | `/ajax/feed/friendstimeline` | GET | count、max_id | 200 / 1 | 25 条原始微博；返回分页字段 |
| 全部关注 | weibo.com | `/ajax/feed/unreadfriendstimeline` | GET | count、list_id、refresh、since_id | 200 / 1 | 15 条原始微博；返回分页字段 |
| 评论相关消息 | weibo.com | `/ajax/message/cmt` | GET | — | 200 / 1 | 16 条原始消息记录 |
| @相关消息 | weibo.com | `/ajax/statuses/mentions` | GET | — | 200 / 1 | 20 条原始记录，均含 retweeted_status；未逐条验证是否为转发通知 |
| 点赞消息 | weibo.com | `/ajax/message/attitudes` | GET | — | 200 / 1 | 20 条原始消息记录 |
| 当前账号资料 | weibo.com | `/ajax/profile/info` | GET | uid | 200 / 1 | 资料身份匹配；含 status_total_counter.total_cnt 转评赞总数字段 |
| 独立身份核对 | weibo.com | `/ajax/statuses/config` | GET | type | 200 / 1 | 未传入 loginUid，仍返回与网页入口匹配的身份 |

### 本轮发现

- `/ajax/config/get_config` 的 `data` 只含 `ab_test`，没有 UID。初次探针把缺少 UID 误判成未登录；使用 `/ajax/statuses/config?type=uid` 独立核对后确认已登录，测试脚本已修正。
- 现有客户端的 `DesktopFeedApi` 首次读取“全部关注”仍依赖 `get_config.data.uid`。本轮发现了这项兼容问题；此处记录的是浏览器接口验证，尚未修复或验证 Flutter 中这条路径。
- `/ajax/statuses/mentions` 的 20 条记录都含被转发微博对象；该结构本身不足以证明 20 条都是发给当前账号的转发通知。本轮未逐条核对消息内容。
- 10 次请求包含一次配置结构诊断及一次不传 `loginUid` 的额外身份核对。首次配置请求在表中按后续诊断结论记为“站点配置”。
- 已测试当前项目列出的全部 8 个桌面读取路径。没有验证桌面端发帖、转评赞写入、下一页或当前项目尚未使用的桌面搜索与详情接口。
- 没有比较两端是否为同一个账号；不要根据两个表的条数推断移动端和桌面端的消息列表应完全一致。

[机器可读 JSON](authenticated-2026-10-08.json) · [此前的静态接口发现清单](interfaces.md)
