# 转发入口下的五个 @ 分类

按用户截图，现有「转发」入口增加五个子项：@我的微博、关注人的微博、原创微博、@我的评论、关注人的评论。它们是官网的提及分类；提及可能发生在原创微博、转发微博或评论中，不能统一按收到的转发通知解析。

## 官网实际请求

2026-10-08，使用 iPhone Air / iOS 27 App 已有 Cookie 打开桌面官网 `/at/weibo`，逐个点击这五个筛选标签。没有重新登录、清理 Cookie 或导入 Brave 账号。

| 标签 | 桌面路径 | 首次加载参数 |
| --- | --- | --- |
| @我的微博 | `/ajax/statuses/mentions` | 无 |
| 关注人的微博 | `/ajax/statuses/mentions` | `filter_by_author=1` |
| 原创微博 | `/ajax/statuses/mentions` | `filter_by_type=1` |
| @我的评论 | `/ajax/comments/mentions` | 无 |
| 关注人的评论 | `/ajax/comments/mentions` | `filter_by_author=1` |

以上路径和参数来自网页实际发出的请求，不是猜测。移动端不带筛选的两项使用此前官网已捕获的 `/message/mentionsAt?page=N` 和 `/message/mentionsCmt?page=N`。带筛选的三个移动端变体尚未验证，所以使用对应的已验证桌面接口。

## 实现

- 不带筛选的微博、评论提及可以使用移动或桌面来源，哪一端返回有效数据就使用哪一端；每个分类分别记录可用来源。
- 桌面筛选条件在每次 `max_id` 分页中保持不变，不在客户端自行推测关注关系或过滤出所谓原创数据。
- 微博提及保留原创和转发微博，不再丢弃没有 `retweeted_status` 的原帖。
- 评论提及解析 `data.comments` 并打开 `status` 指向的原帖，独立于收到的评论通知 `/ajax/message/cmt`。
- 五个标签可横向滚动，复用现有消息列表组件，各自保存列表、游标和滚动位置；首次访问才加载。会话变化时重置所有分类缓存。
- 点开微博提及的原帖时，避免在消息项中重复显示同一份正文预览。

## 本次真实 iOS 会话结果

官网五项分别返回 1、0、0、0、0 条。原生 App 的真实 `MessagesApi` 调用和 `MessagesPage` 切换也分别显示 1、0、0、0、0 条。第一项使用移动端，其余使用桌面端；移动端第一项下一页无数据后尝试桌面端，返回同一条记录并结束分页，列表控制器按消息 ID 去重。

这些数量仅描述本次 iPhone Air 的保存会话，不是未读数量或总量，不是 Brave 账号的数据，也不是测试构造数据。四个空分类完成了接口与界面的空列表验证；非空评论提及的解析由回归测试覆盖，本次账号没有提供其非空真实样本。

## 检查

- 全量 160 项测试通过，静态分析没有问题。
- `test/mention_categories_test.dart` 覆盖原创保留、评论提及关联原帖、两类提及分页隔离、凭据目的地限制、三个筛选的游标参数和五个标签的独立缓存。
- `integration_test/mention_webpage_test.dart` 观察官网标签实际请求。
- `integration_test/mention_categories_live_test.dart` 使用真实 App API、既有会话，核对逐项渲染数量并读取后续页。

运行原生集成测试必须使用 `--no-uninstall --no-pub`。日志只记录分类、来源、接口路径、筛选值、状态和条数，不记录 Cookie、UID、用户名或正文。
