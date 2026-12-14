# 微博前端 JavaScript 调用链调查

调查日期：2026-10-09。状态：本轮限定脚本范围内已完成。App 代码没有改动。

已下载并解析 **68 个官方公开脚本**（9,475,830 bytes），解析错误 **0**。形成 **36 条重点功能调用链**、**58 处精确源码摘录**，以及 **383 个 host + path 候选**。候选包含动态模板、地址片段、监控与写入路径，不等于 383 个可用业务接口。

入口及相关依赖由当前桌面入口 index-Xve1TSN5.js 和移动入口 app.e5a067e2.js 的资源地址、Vite／Webpack 模块引用获得；同 CDN 显式 JS 依赖已补齐。桌面入口 SHA-256：`af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`。

[候选路径完整表格](frontend-paths-2026-10-09.md) · [机器清单 JSON](frontend-trace-2026-10-09.json) · [源码证据](frontend-trace-evidence-2026-10-09.md) · [移动表情基线 JSON](emoji-static-mobile-2026-10-09.json)

## 证据怎样阅读

- **当前源码**：页面／组件配置 → 选择函数 → 参数来源 → 请求插件 → 接口 → 响应与分页。源码中的写入分支没有执行。
- **历史网页请求**：与 [2026-10-08 逐功能抓取](page-capture-2026-10-08.md) 按 host + path + method 关联；61 个候选路径存在同路径 GET 记录。某路径出现过不证明所有筛选、游标或当前权限有效。原有 80 路径统计与本轮静态候选统计口径不同，不能直接相减当作新增可用接口。
- **本轮当前网页实读**：只确认一项桌面 /ajax/statuses/config：Brave 已有登录会话返回 HTTP 200、ok=1，观察到 ZH_CN、phrase/url、PC热门表情 181 项和其他 85 项。筛选后的控制台输出截断，未确认完整分组、仅解析分组当前内容或总数量。
- **App 验证**：本轮没有在 Flutter App 复测。Brave 与 iOS 账号不同，网页结果没有充当 iOS 验收。没有重新登录、导出 Cookie、删除会话或执行社交写入。

## 重点功能调用链

接口主机按桌面 weibo.com、移动 m.weibo.cn 标注；rm.api.weibo.com 单独列出。没有设定固定端优先级，实际接入时依据有效响应与对应站点会话选择。

### 信息流

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C01 桌面全部关注／桌面 | GET `weibo.com/ajax/feed/unreadfriendstimeline` | 分组返回的 gid → list_id；refresh=4、since_id、max_id、count → 顶层 statuses、max_id_str、since_id、max_id、total_number、no_cache | 下一页发送原样 max_id_str；max_id 终止标志；按微博 mid 去重 | [E09](frontend-trace-evidence-2026-10-09.md#e09)、[E10](frontend-trace-evidence-2026-10-09.md#e10) |
| C02 桌面最新／原创／视频／桌面 | GET `weibo.com/ajax/feed/friendstimeline` | 11000/11001/11002 分组 gid → list_id 与 fid；refresh=4、count、max_id → 同全部关注；标题来自分组，不把所有分支叫作最新微博 | 同上；不以排序已取到的数据证明完整时间线 | [E09](frontend-trace-evidence-2026-10-09.md#e09)、[E10](frontend-trace-evidence-2026-10-09.md#e10) |
| C03 桌面自定义分组／桌面 | GET `weibo.com/ajax/feed/groupstimeline` | list_id、refresh=4、max_id、fast_refresh=1、count → statuses 与游标 | max_id_str | [E09](frontend-trace-evidence-2026-10-09.md#e09)、[E10](frontend-trace-evidence-2026-10-09.md#e10) |
| C04 移动关注／好友圈／悄悄关注／分组／移动 | GET `m.weibo.cn/feed/friends`<br>`m.weibo.cn/feed/circle`<br>`m.weibo.cn/feed/private`<br>`m.weibo.cn/feed/group` | api/config/list 构造导航；分组使用 gid，typeId=max_id → data.statuses 或 data.cards；data.max_id、cardlistInfo.since_id/page | nextPageApi 按 typeId、since_id、page 选择下一页参数 | [E11](frontend-trace-evidence-2026-10-09.md#e11)、[E12](frontend-trace-evidence-2026-10-09.md#e12)、[E13](frontend-trace-evidence-2026-10-09.md#e13)、[E53](frontend-trace-evidence-2026-10-09.md#e53)、[E56](frontend-trace-evidence-2026-10-09.md#e56) |
| C05 移动推荐容器／趋势／移动 | GET `m.weibo.cn/api/container/getIndex`<br>`m.weibo.cn/api/feed/trendtop` | containerid 由 channel.gid 获得；openApp=0；custom 通道可返回 url → data.cards/statuses、cardlistInfo、trends | nextPageApi 优先 since_id，否则 page；按容器类型继续 | [E11](frontend-trace-evidence-2026-10-09.md#e11)、[E12](frontend-trace-evidence-2026-10-09.md#e12)、[E13](frontend-trace-evidence-2026-10-09.md#e13)、[E53](frontend-trace-evidence-2026-10-09.md#e53)、[E54](frontend-trace-evidence-2026-10-09.md#e54) |

### 消息通知

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C06 收到的评论／关注人的评论／发出的评论／桌面 | GET `weibo.com/ajax/message/cmt`<br>`weibo.com/ajax/message/myCmt` | 收到：无作者筛选；关注人：filter_by_author=1；发出：myCmt；max_id → data.comments、data.next_cursor；检查业务 ok | 每个筛选单独保存游标，next_cursor → max_id | [E03](frontend-trace-evidence-2026-10-09.md#e03)、[E04](frontend-trace-evidence-2026-10-09.md#e04)、[E05](frontend-trace-evidence-2026-10-09.md#e05) |
| C07 @我的微博／关注人的微博／原创微博／桌面 | GET `weibo.com/ajax/statuses/mentions` | 关注人 filter_by_author=1；原创 filter_by_type=1；max_id → data.statuses、next_cursor | next_cursor → max_id；原创筛选不是客户端删掉所有带转发字段的帖子 | [E03](frontend-trace-evidence-2026-10-09.md#e03)、[E04](frontend-trace-evidence-2026-10-09.md#e04) |
| C08 @我的评论／关注人的评论提及／桌面 | GET `weibo.com/ajax/comments/mentions` | 关注人 filter_by_author=1；max_id → data.comments、next_cursor | next_cursor → max_id；与收到的评论通知分开 | [E03](frontend-trace-evidence-2026-10-09.md#e03)、[E04](frontend-trace-evidence-2026-10-09.md#e04) |
| C09 收到的赞／桌面 | GET `weibo.com/ajax/message/attitudes` | max_id → data.attitudes、next_cursor | next_cursor → max_id | [E03](frontend-trace-evidence-2026-10-09.md#e03)、[E05](frontend-trace-evidence-2026-10-09.md#e05) |
| C10 移动评论／发出评论／微博提及／评论提及／赞／移动 | GET `m.weibo.cn/message/cmt`<br>`m.weibo.cn/message/myCmt`<br>`m.weibo.cn/message/mentionsAt`<br>`m.weibo.cn/message/mentionsCmt`<br>`m.weibo.cn/message/attitude` | 分类 api → loader；page 从 1 开始 → data.data 或 data；maxPage 默认 0 | page 递增；当前移动配置没有证明三个关注人／原创筛选参数 | [E06](frontend-trace-evidence-2026-10-09.md#e06)、[E07](frontend-trace-evidence-2026-10-09.md#e07)、[E08](frontend-trace-evidence-2026-10-09.md#e08) |

### 帖子详情

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C11 桌面正文／桌面 | GET `weibo.com/ajax/statuses/show` | 路由 id、locale、isGetLongText=true → 响应顶层微博对象；ok/error_code/message 决定可读／不可读 | 单条 | [E14](frontend-trace-evidence-2026-10-09.md#e14)、[E55](frontend-trace-evidence-2026-10-09.md#e55) |
| C12 桌面展开长文／桌面 | GET `weibo.com/ajax/statuses/longtext` | id → data.longTextContent；与 /ajax/statuses/extend 的阅读量用途区别 | 单条 | [E17](frontend-trace-evidence-2026-10-09.md#e17)、[E58](frontend-trace-evidence-2026-10-09.md#e58) |
| C13 桌面转发列表／桌面 | GET `weibo.com/ajax/statuses/repostTimeline` | id、page、moduleID=feed、count → data[]、max_page、total_number、hot_reposts_total、empty_tip | page 递增，检查 max_page | [E15](frontend-trace-evidence-2026-10-09.md#e15) |
| C14 桌面评论／子回复／桌面 | GET `weibo.com/ajax/statuses/buildComments` | 一级 is_mix=0/fetch_level=0；子回复 is_mix=1/fetch_level=1；id、uid、max_id、count、locale；过滤来自 filter_group.param → data[]、max_id、total_number、filter_group、tip_msg、trendsText；回复可用 anchor_id | max_id，保留服务端筛选；max_id=0 结束 | [E15](frontend-trace-evidence-2026-10-09.md#e15)、[E16](frontend-trace-evidence-2026-10-09.md#e16) |
| C15 桌面点赞人列表／桌面 | GET `weibo.com/ajax/statuses/likeShow` | id、attitude_type=0、attitude_enable=1、page、count → data[]、total_number | page；本轮只有源码证据，未调用 | [E15](frontend-trace-evidence-2026-10-09.md#e15) |
| C16 移动正文与展开／移动 | GET `m.weibo.cn/statuses/show`<br>`m.weibo.cn/statuses/extend` | id 来自路由／微博数据 → data 为微博；extend → data.longTextContent | 单条；这里没有 /api 自动前缀 | [E18](frontend-trace-evidence-2026-10-09.md#e18)、[E19](frontend-trace-evidence-2026-10-09.md#e19) |
| C17 移动评论一级与子回复／移动 | GET `m.weibo.cn/comments/hotflow`<br>`m.weibo.cn/comments/hotFlowChild` | 一级 id、mid、max_id_type；续页 max_id；子回复 cid、max_id、max_id_type → 一级 data.data + data.max_id/max_id_type；子回复顶层 data[]、max_id/max_id_type、rootComment[]、total_number | 一级、子回复结构不同，不套同一个 JSON 层级 | [E20](frontend-trace-evidence-2026-10-09.md#e20)、[E21](frontend-trace-evidence-2026-10-09.md#e21)、[E22](frontend-trace-evidence-2026-10-09.md#e22)、[E23](frontend-trace-evidence-2026-10-09.md#e23) |
| C18 移动转发与点赞人列表／移动 | GET `m.weibo.cn/api/statuses/repostTimeline`<br>`m.weibo.cn/api/attitudes/show` | id、page → data.data[]、total_number、max；转发 hot_data 单独存储 | page；hot_data 不冒充普通分页列表 | [E20](frontend-trace-evidence-2026-10-09.md#e20)、[E21](frontend-trace-evidence-2026-10-09.md#e21)、[E22](frontend-trace-evidence-2026-10-09.md#e22) |

### 用户／搜索／收藏

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C19 桌面用户资料及统计／桌面 | GET `weibo.com/ajax/profile/info` | uid 来自路由 → data.user；粉丝 followers_count 等、关注 friends_count；status_total_counter.total_cnt/total_cnt_format 与 repost_cnt/comment_cnt/like_cnt | 单条；缺失统计不使用已加载帖子累加补成总数 | [E24](frontend-trace-evidence-2026-10-09.md#e24)、[E25](frontend-trace-evidence-2026-10-09.md#e25) |
| C20 桌面个人微博及个人搜索／桌面 | GET `weibo.com/ajax/statuses/mymblog`<br>`weibo.com/ajax/profile/searchblog`<br>`weibo.com/ajax/statuses/searchProfile`<br>`weibo.com/ajax/profile/myhot`<br>`weibo.com/ajax/statuses/likelist` | uid、page、feature、since_id；q 存在选 searchblog；原创 hasori=1；特定分支移除 feature → data.list、since_id、total、status_visible、bottom_tips_visible/text | since_id 与 page；空页仍有有效游标可能显示手动继续，不立即当末尾 | [E26](frontend-trace-evidence-2026-10-09.md#e26) |
| C21 桌面关注内容内搜索／桌面 | GET `weibo.com/ajax/statuses/search` | 搜索条件加 atten=1、count=10、page → 顶层 statuses、total_number、absstr | page；是关注信息流内搜索，非所有公开微博搜索 | [E28](frontend-trace-evidence-2026-10-09.md#e28) |
| C22 桌面搜索容器／桌面 | GET `weibo.com/ajax/search/all` | containerid、page=1、count=20、mark → data.cards、channel_list、head_data、cardlist_title | 本摘录追踪初始容器；不把它自动等同 s.weibo.com 全站 HTML 搜索 | [E27](frontend-trace-evidence-2026-10-09.md#e27) |
| C23 搜索建议／桌面 | GET `weibo.com/ajax/side/search` | q → data.hotquery 与 data.users；热门建议截取前三项 | 输入建议，非正文检索结果 | [E52](frontend-trace-evidence-2026-10-09.md#e52) |
| C24 移动搜索建议／移动 | GET `m.weibo.cn/api/search/suggest` | keyword → data.users、suggestion；页面拼装用户／关键词建议 | 建议列表 | [E51](frontend-trace-evidence-2026-10-09.md#e51) |
| C25 桌面收藏／桌面 | GET `weibo.com/ajax/favorites/all_fav` | page、tid、with_total=true → data.status、data.total_number；顶层 total_page、count | page；请求序号丢弃过时响应 | [E29](frontend-trace-evidence-2026-10-09.md#e29) |
| C26 桌面关注分组成员／桌面 | GET `weibo.com/ajax/profile/getGroupMembers` | list_id 来自分组 idstr、page → data.users、next_cursor | page 递增，同时以 next_cursor=0 或空 users 判断末尾 | [E30](frontend-trace-evidence-2026-10-09.md#e30) |

### 表情

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C27 桌面表情目录／桌面 | GET `weibo.com/ajax/statuses/config` | 已有 composerConfig 时复用，缺失时获取 → data.emoticon.ZH_CN[group][]：phrase/url；可另有 emoticonRender 映射 | 目录整批加载；面板剔除仅解析，渲染递归遍历完整目录 | [E31](frontend-trace-evidence-2026-10-09.md#e31)、[E32](frontend-trace-evidence-2026-10-09.md#e32)、[E33](frontend-trace-evidence-2026-10-09.md#e33)、[E34](frontend-trace-evidence-2026-10-09.md#e34) |

### 会话／实时更新

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C28 桌面初始化／桌面 | GET `weibo.com/ajax/getSpaConfig` | 优先已有 window.$CONFIG，缺失才请求 → data 配置 → store.updateConfig | 启动加载；源码不能解释所有 Cookie 恢复异常 | [E37](frontend-trace-evidence-2026-10-09.md#e37) |
| C29 桌面未读红点／桌面 | GET `rm.api.weibo.com/2/remind/push_count.json` | JSONP；with_dm_group/with_reminding/with_settings/with_dm_unread 等配置字段；source 为公开源码常量 → code=1、data → updateUnread；另算 chatPro | 登录 isNormal 后启动；30 秒轮询，并监听 visibilitychange；非系统推送 | [E37](frontend-trace-evidence-2026-10-09.md#e37) |
| C30 桌面配置刷新／桌面 | GET `weibo.com/ajax/config/get_config` | 无本函数显式业务参数；检查距上次刷新时间 → data → window.$REFRESHCONFIG；可用 BroadcastChannel 共享 | 15 分钟间隔；不等于延长 Cookie 有效期 | [E38](frontend-trace-evidence-2026-10-09.md#e38) |
| C31 移动未读红点／移动 | GET `m.weibo.cn/api/remind/unread` | t 为时间戳随机数；在线才请求 → data；mention=mention_cmt+mention_status | 20 秒轮询；消息页面离开时调用 clearUnreadTimer | [E39](frontend-trace-evidence-2026-10-09.md#e39)、[E57](frontend-trace-evidence-2026-10-09.md#e57) |
| C32 移动配置刷新／移动 | GET `m.weibo.cn/api/config` | 配置刷新函数，页面生命周期调用 → data 配置合并到 store | refreshConfig 距上次超过 5 分钟才刷新；不是每 5 分钟必定发送 | [E40](frontend-trace-evidence-2026-10-09.md#e40) |
| C33 移动私信／群聊取消息／移动 | GET `m.weibo.cn/api/chat/list`<br>`m.weibo.cn/api/groupchat/list` | uid+unfollowing 或 gid；count；可选 ext；增量 since_id/is_continuous=1；历史 max_id 或群聊 max_mid → data.msgs、users、last_read_mid、title；私信反转；历史移除边界重复 | 每 1 秒检查；初始请求间隔 3 秒，空批退避到 10 秒，积压时更频繁；未读取真实私信 | [E41](frontend-trace-evidence-2026-10-09.md#e41)、[E42](frontend-trace-evidence-2026-10-09.md#e42)、[E43](frontend-trace-evidence-2026-10-09.md#e43)、[E44](frontend-trace-evidence-2026-10-09.md#e44) |

### 写入：仅静态

| 功能／端 | 接口 | 参数 → 响应 | 分页／处理要点 | 证据 |
| --- | --- | --- | --- | --- |
| C34 桌面评论／回复／转发／桌面 | POST `weibo.com/ajax/comments/create`<br>`weibo.com/ajax/comments/reply`<br>`weibo.com/ajax/statuses/normal_repost` | 按 action 拼 /ajax 前缀；id、cid、comment、pic_id、is_repost/is_comment 等；详情见函数 → 业务 ok>0 且无 error 才更新列表；经过 E01 请求插件 | 没有执行／发送；源码记录不是写入兼容性验收 | [E45](frontend-trace-evidence-2026-10-09.md#e45)、[E01](frontend-trace-evidence-2026-10-09.md#e01) |
| C35 移动评论／回复／转发／移动 | POST `m.weibo.cn/api/comments/create`<br>`m.weibo.cn/api/comments/reply`<br>`m.weibo.cn/api/statuses/repost` | content、mid、cid；完整编辑器可加 visible、dualPost、picId；插件附 st/_spr → ok>0 → successCallback／emit success | 没有执行；未读接口可用不证明这些写入接口可用 | [E46](frontend-trace-evidence-2026-10-09.md#e46)、[E47](frontend-trace-evidence-2026-10-09.md#e47)、[E48](frontend-trace-evidence-2026-10-09.md#e48)、[E02](frontend-trace-evidence-2026-10-09.md#e02) |
| C36 移动点赞／取消赞及转发权限按钮／移动 | POST `m.weibo.cn/api/attitudes/create`<br>`m.weibo.cn/api/attitudes/destroy` | id、attitude=heart；showRt 判断 visible.type>0 隐藏转发 → ok>0 才更新 liked/attitudes_count；可见范围不是服务端授权的替代 | 没有执行；按钮规则来自当前网页源码 | [E49](frontend-trace-evidence-2026-10-09.md#e49)、[E50](frontend-trace-evidence-2026-10-09.md#e50)、[E02](frontend-trace-evidence-2026-10-09.md#e02) |

## 请求封装与登录依赖

桌面组件通过全局 `$http=axios`，同站相对 URL，`withCredentials=true`，`X-Requested-With`，表单 POST 编码，并附页面版本请求头。拦截器删除空值但保留数字 0。特定点赞、评论、回复、转发、发帖路径在检测组件存在时获取其返回的 rid 并放入 fp；这只是当前源码的条件行为，未证明所有账号请求都必须具有该字段，更没有尝试规避它。业务 `ok=-100` 触发登录／跳转，`ok=0` 再按 alert、confirm、toast、captcha 处理。见 [E01](frontend-trace-evidence-2026-10-09.md#e01)。

移动插件 baseURL 为 `m.weibo.cn`（同站 .weibo.cn 环境可用当前主机），并没有给所有路径统一加 `/api`。配置 `withCredentials`、`X-Requested-With`、`MWeibo-Pwa`；GET 可加 standalone，POST 从 config 取 st，加 _spr，并进行表单编码。验证码失败分支与业务错误处理见 [E02](frontend-trace-evidence-2026-10-09.md#e02)。源码配置不能单独证明匿名权限、Cookie 生命周期或 App WebView 恢复是否成功。

因此路径相同还不够：站点会话、方法、参数、游标类型、响应层级和业务错误均应纳入接口适配。HTTP 200 不能直接当成取到了有效列表；页面初始化前后的空响应原因仍未被本轮定位。

## 表情系统的直接依据

桌面加载 `/ajax/statuses/config`，读取 `data.emoticon.ZH_CN`。面板明确排除 **仅解析** 分组；正文先查 `emoticonRender[token]`，否则递归遍历整个 emoticon 对象寻找 phrase/url，找不到保留原文本。它说明“面板是否展示”和“正文能否渲染”是两套状态，不能从面板消失直接删除本地识别记录。见 [E31](frontend-trace-evidence-2026-10-09.md#e31)–[E34](frontend-trace-evidence-2026-10-09.md#e34)。

移动表情组件引用 vendor 中模块 7851/b1f1/3579/bbf1/1b8b 的名称列表，7694 为 Unicode 列表，2755 为名称到 source/class/group 映射。解析 JSON 字面量获得 **308 个资源映射**，其中 **28 个名称未列入这套移动面板源码**；这不表示它们全部已下架或仍能被服务端接受。最近使用以 H5_COMPOSE_USED_EMOTION 保存，最多 21 项；插入时生成字面 `[名称]`，Unicode 和 →_→ 单独处理。见 [E35](frontend-trace-evidence-2026-10-09.md#e35)、[E36](frontend-trace-evidence-2026-10-09.md#e36) 及基线 JSON 的模块位置。

实现时可合并最新桌面目录、历次本地目录与帖子自身 img alt/src；分别存储解析映射、面板可见、发送验证状态与资源版本。更新当前目录时保留旧映射，不能把目录缺失自动变成“不可发送”。本轮只生成研究基线，没有实现 Flutter 表情渲染／选择面板，也没有发帖验证旧表情。

## 红点、聊天与系统推送的边界

桌面未读红点是 JSONP 计数请求，登录分支每 30 秒刷新并监听页面可见性。移动未读计数是每 20 秒的在线轮询。移动聊天每 1 秒检查，实际请求间隔受 3 秒初始值、无消息退避与积压调节控制，范围可到 1–10 秒。这些是网页前台机制，不能当作 Android 后台长驻、FCM、厂商推送或 APNs 的实现证据。没有请求真实私信。见 [E37](frontend-trace-evidence-2026-10-09.md#e37)–[E44](frontend-trace-evidence-2026-10-09.md#e44)。

本轮主站应用脚本里的 WebSocket 字样还涉及视频流库；仅凭库字符串不能证明私信使用 WebSocket。桌面外链聊天服务的独立脚本、官方移动 App 私有协议、服务端消息队列与原生推送 SDK 不在本轮限定脚本集内。

## 完成范围与剩余验证

完成的是当前官方脚本集的候选路径提取、上述重点模块的调用链／参数／响应追踪和既有请求关联。没有批量试调用候选地址，没有穷尽每个业务分支或所有微博产品。可见范围、被删除／精选评论、原创筛选、历史消息与登录依赖必须以实际响应为准；源码里的 UI 判断不替代服务端权限。

本轮没有处理 App 现有评论初始化异常、离线缓存、推送或新的 UI 功能。桌面 likeShow、当前仅解析目录内容、匿名权限、所有参数变体、长期 Cookie 寿命以及跨端完整兼容性仍缺少本轮实测，已明确标为未验证。

## 进度与续跑断点

- [x] 核对项目上下文和 2026-10-08 网页请求证据。
- [x] 更新每小时续跑任务，遇到额度或中断时可读取本文件。
- [x] 保存当前入口、动态模块及同 CDN 显式依赖，记录 HTTP 状态和 SHA-256。
- [x] Acorn 静态解析，处理动态模板与路径片段。
- [x] 完成重点调用链、消息分类、表情与网页轮询机制追踪。
- [x] 生成可查看的表格、机器清单、源码摘录及表情基线。
- [x] 验证来源哈希、源码位置、文档引用与统计一致性；更新上下文。
- [x] 暂停已完成的续跑任务。

校验已通过：68 个来源哈希、58 处摘录、36 条调用链路径、383 条候选记录、文档链接及 308 项表情映射。详情见 [校验结果](frontend-trace-verification-2026-10-09.json)；这是研究产物一致性校验，不是服务端接口或 Flutter 功能验收。

若后续扩展调查，先读取当前报告与 CONTEXT.md，不重复网页操作、不清理登录状态。本次研究没有开启任何账号写入或 App 功能修改。
