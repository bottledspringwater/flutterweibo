# 微博网页 HTML 解析调查

日期：2026-10-09。状态：本轮约定页面范围内已完成，证据与解析样例已验证。

**HTML 解析有两处实际价值：桌面搜索直接返回结果 HTML；移动正文页在 HTML 内嵌 `$render_data` JSON。桌面／移动首页与本次个人主页样本主要是应用外壳，不能只靠原始 HTML 读取信息流。图片搜索又是另一种情况：初始 HTML 是加载占位，后续 JSON 请求生成图片 DOM。**

本轮没有修改 Flutter 功能，也没有进行 App／设备验收。Brave 网页里的结果数量只描述本次网页样本。

## 范围和完成标准

本轮调查当前桌面／移动主页、桌面搜索六种入口，以及已有登录网页中可安全观察的 DOM 结构。比较 HTTP 原始 HTML、浏览器渲染 DOM、内嵌数据与 JSON 请求，判断哪些字段能直接解析、哪些仅是应用外壳、哪些依赖登录或后续请求。视取得的页面补充公开用户／正文与旧版 HTML 的结果，不把无法访问的页面编造成已验证。

完成标准：保存脱敏结构样本与采集条件；记录可复现选择器、字段来源、分页／全文／媒体局限；输出功能对照表、机器数据及解析验证。调查不是将所有页面转成 App 功能，也不意味着穷尽所有微博页面。

## 约束

- 使用 Brave 已有登录，不重复登录、清理 Cookie、导出凭证或导入浏览器 Cookie。
- 不执行关注、发帖、评论、转发、点赞、私信及其他账号写入。
- 不保存真实 UID、帖子 ID、私人正文、搜索结果正文、Cookie／Token 或原始登录 HTML；只保存结构、字段名、选择器、脱敏节点和摘要。
- 公开匿名 HTML 可在内存中解析，保存脱敏结果及哈希；访问失败、访客挑战与登录重定向分别标注。
- Brave 与 iOS 不同账号，不将网页样本当作 App 验收。接口来源没有固定端优先级。

## 进度／断点

- [x] 核对上下文、前端 JS 调查与此前六种搜索文档导航。
- [x] 重新启用每小时续跑任务，保存本文件作为断点。
- [x] 匿名 HTTP HTML 结构采样，记录重定向与访问限制。
- [x] 比较已有登录 Brave 页面 DOM 和内嵌数据的脱敏结构。
- [x] 追踪搜索结果卡片、链接、全文／分页及媒体节点可解析范围。
- [x] 生成解析样例、结构验证、功能对照表及机器数据。
- [x] 核对证据与限制；CONTEXT.md 记录本轮结果。续跑任务 `automation` 已由工具确认暂停（PAUSED），避免重复调查已完成内容。

## 当前网页实测

原始 HTML 通过浏览器同源 GET 读取，在内存中分析后丢弃。DOM 是当前网页运行 JavaScript 后的结构。表内数值是采样节点数，不是接口总量、搜索总结果数或用户消息数。

| 页面／采样 | 原始 HTML | 渲染后的结构／内嵌数据 | 可采用的读取方式 |
| --- | --- | --- | --- |
| 桌面首页 `weibo.com/` | 7,555 字节，空 `#app`，0 条 `.wbpro-feed-content` | 本次 DOM 有 15 张虚拟列表卡片 | 继续读 JSON；仅抓原始 HTML 得不到微博 |
| 移动首页 `m.weibo.cn/` | 10,513 字节，4 张加载占位，0 个 `.weibo-text` | 本次 DOM 有 20 张 `.card9`，22 个正文节点，包含嵌套原文 | JSON；卡片类名存在不等于有数据 |
| 移动正文 `/status/{id}` | 15,807 字节，0 个正文 DOM 节点 | 原始脚本内的 `$render_data` 是长度 1 的 JSON 数组；首项 `status` 有正文、作者与统计 | 可以直接解析内嵌 JSON，再由 Flutter 展示，不必执行网页脚本 |
| 移动个人主页 `/profile/{uid}` | 10,492 字节，4 张占位，0 个 `.profile-header`／正文节点 | 本次 DOM 有资料头和 10 张微博卡片 | 资料／列表 JSON；本次原始 GET 省略入口链接的 `user_token` 查询参数 |
| 搜索／综合 `/weibo` | 25 张带 `mid` 的微博卡片，其中 14 张带隐藏全文 | DOM 仍为 25 张；运行后的图片／视频节点另有增加 | 可直接解析 HTML 中的作者、时间、正文、缩略图、统计与分页链接 |
| 搜索／实时 `/realtime`，官网导航参数 | 10 张卡片，10 张带全文 | 已验证原始 HTML 结构 | 可解析 HTML；必须保留 `rd=realtime&tw=realtime` 等实际筛选条件 |
| 搜索／用户 `/user` | 19 张 `.card-user-b` | 昵称、头像、资料与分页结构直接存在 | 可解析用户 HTML，不能当作微博卡片解析 |
| 搜索／视频 `/video`，官网导航参数 | 10 张微博卡片，2 张带隐藏全文；原始 `<video>` 为 0 | 卡片存在，不表示播放地址已经提取 | 可解析卡片；播放资源仍需结合媒体数据或接口 |
| 搜索／图片 `/pic` | 初始结果图片为 0，显示“正在加载，请稍候...” | 之后出现 51 个 `img[node-type="pic"]`；`.list-wrap img` 共 102 个，包含头像 | 动态 JSON 生成 DOM；不能把初始占位当成真实空列表 |
| 搜索／话题 `/topic` | 1 张 `.card-direct-topic`，包含封面和名称链接 | `.card-topic` 这个猜测选择器为 0，并不代表没有话题结果 | 按真实 `.card-direct-topic` 结构解析 |

综合搜索的官网第二页链接也做了原始 GET：HTTP 200，10 张微博卡片。只验证这一页，没有遍历全部搜索结果。

匿名请求另做了 9 个结构样本：桌面首页、移动首页及六类搜索均被导向访客系统，最终 HTTP 200，但没有业务结果。旧版 `weibo.cn/` 返回 HTML，有 20 个通用 `.c`，没有 `.ctt` 正文节点；本轮未建立旧版真实微博读取证据。web 抓取器结果与本地 HTTP／登录浏览器证据分别记录，未混用。

## 可复现的字段定位

| 对象 | 已观察的结构 | 解析注意点 |
| --- | --- | --- |
| 搜索微博根节点 | `.card-wrap[mid]`，`action-type="feed_list_item"` | `mid` 用于关联帖子；泛用 `.card-wrap` 还包含其他模块 |
| 作者与头像 | `.info .name`、`.avator img` | 用户链接、昵称与头像分别读取；不要仅依靠屏幕位置 |
| 时间与来源 | `.from a`，本次首卡有 2 个链接 | 时间链接与来源链接分别识别，不能把两段直接作为同一字段 |
| 正文 | `[node-type="feed_list_content"]` | 是富文本，含链接、图片表情等，不应只截取纯文本 |
| 隐藏全文 | `[node-type="feed_list_content_full"]` | 本次综合页 14 个全文节点均为 `display:none`；仍能从原始 HTML 解析。缺失时不能认为所有正文都完整 |
| 展开／收起 | `[action-type="fl_unfold"]`／`fl_fold` | 实际不是猜测的 `feed_list_unfold`；后者匹配 0 个 |
| 转评赞 | `.card-act li`，首卡 3 项 | “评论”“赞”等无数字标签不能直接作为解析失败，也不能凭标签实现写入 |
| 图片 | `.media-piclist img`；父 `li[action-type="fl_pics"]` 带 `action-data` | 本次有 45 个缩略图节点；`src` 与 `data-gifviedo` 属性并不证明取得了原图或 Live Photo 视频 |
| 分页 | `ul.page-list` 中的含 `page` 查询参数链接；`[action-type="go_page"]` | 保留原搜索、筛选参数；下一页根据当前页面的实际链接读取 |
| 用户结果 | `.card-user-b .name`、`.card-user-b .avator img`、`.card-user-b .info` | 本次分别匹配 19 个；分页为 `.m-page2` |
| 话题结果 | `.card-direct-topic .info .name`、`.pic-l` 封面链接 | 本次卡片有 2 个链接和 1 张封面，不等同于微博列表 |
| 桌面动态卡片 | `.wbpro-scroller-item` 下 `.wbpro-feed-ogText`／`.wbpro-feed-reText` | 区分当前微博与转发原文；`data-index` 是视图索引，不是微博 ID。虚拟 DOM 只包含当前保留的节点 |
| 移动动态卡片 | `.card9` 下 `.weibo-top h3`／`h4`、`.weibo-text`、`.weibo-rp` | 正文节点可能包含嵌套转发，不能按 `.weibo-text` 数量计算帖子数 |
| 表情 | 富文本中的 `img[alt]` 与 `src` | 应保存“表情名称—资源”对应关系；只取纯文本会丢失图像资源。HTML 可补充已显示的表情，不能证明所有隐藏表情仍可发送 |

桌面昵称和时间同时观察到 `_name_ygi5b_120`、`_time_1tpft_33` 这类构建生成的类名，不能把这些后缀当作长期稳定契约。缺失字段应触发结构变化诊断。

## 内嵌 JSON 与单页导航遗留

正文原始响应的形状是：

```js
var $render_data = [{ status: /* JSON 对象，实际使用 JSON 解析 */ }];
```

这是形状示意，注释不是实际 JSON。真实样本已经通过严格 JSON 解析。`status` 包含 `id`、`mid`、`text`、`created_at`、`source`、`user`、`visible`、`can_remark`、转评赞计数、`isLongText` 等 47 个字段；作者对象含 28 个字段，包括昵称、头像、粉丝／关注数。只保存字段名，不保存值。`status.user` 是帖子作者，不能用它判断当前登录账号。

本次正文样本没有图片或 `page_info`，因此没有建立内嵌 JSON 读取各种视频／Live Photo 的实证，也不能保证所有长微博都在这个入口返回完整正文。权限、删除／屏蔽、会话失效与结构缺失需要分别处理。

从这个正文进入个人主页后，运行时 `window.$render_data.status` 仍存在；但当前个人主页原始响应解析后没有 `status`。这是实际观察到的单页导航遗留。解析应以**当前 URL 的新响应**为准；仅查看运行时全局对象，可能把上一页帖子误认成当前页数据。

## 图片：HTML 与 JSON 混合路线

图片页实际加载 [官方 picFeedList.js](https://js.t.sinajs.cn/t4/apps/searchpc/js/pcNew/js/conf/picFeedList.js)。公开脚本 SHA-256、语法分析与四处源码定位均已保存。

| 路径 | 证据 | 当前可确认内容 |
| --- | --- | --- |
| `GET /ajax_pic/list` | 页面 XHR 资源元数据＋公开脚本＋已出现的图片 DOM | 参数包括 `q`、`page`，公共传输层增加 `_t`／`__rnd`；源码将 `data.pic_list` 组装成图片 HTML，使用 `data.is_end` 判断结束 |
| `GET /ajax_pic/one` | 仅公开脚本 | 大图面板读取 `data.html`；本轮没有实读这个响应 |
| `/ajax_pic/gs/picone`、`/ajax_pic/mblog/showvideo` | 仅公开脚本 | 不列为已验证可用接口；没有执行这些请求 |

手动重放已观察的 `/ajax_pic/list` URL，只得到 HTTP 200、`code="100001"`，没有 `data`。因此**没有宣称图片 API 重放已经可用**，也没有将 DOM 的 51 张图片冒充为重放返回值。后续若接入这个功能，需要进一步核对官网完整请求条件。通用 AJAX 请求头的补充尝试没有取得可核实结果，不计入验证。

## 对当前客户端的用途

继续使用能返回有效数据的 JSON 来源。HTML 的补充价值集中在搜索结果、正文内嵌数据，以及个别接口返回的 HTML 片段；没有固定移动端／桌面端优先级。

读取流程可以是：检查返回页／响应类型 → 排除访客或登录页 → 检查具体功能所需字段 → 尝试当前功能已验证的另一来源 → 保留明确的空结果或失败状态。当前 App 没有接入本轮 HTML 解析器；没有为每次浏览新增 WebView 渲染。

搜索“实时”属于搜索筛选，不是关注列表的“最新微博”，不能拿它替代已讨论的关注时间线。

## 交付与验证

- [匿名原始 HTML 结构摘要](html-public-2026-10-09.json)：9 个样本。
- [Brave 原始 HTML／DOM／内嵌字段证据](html-browser-2026-10-09.json)：23 条结构或验证记录，包含图片重放失败。
- [图片公开源码定位](html-pic-source-2026-10-09.json)：4 处 UTF-16 位置；源码语法分析 0 错误。
- [脱敏结构解析器](../../work/html_investigation_2026-10-09/inspect_html.py)、[15 项契约验证](../../work/html_investigation_2026-10-09/test_inspect_html.py)、[6 个合成结构样例](../../work/html_investigation_2026-10-09/fixtures/)。
- [完整离线核验结果](html-verification-2026-10-09.json)：15 项解析测试、14 项证据一致性检查通过。这验证调查工具与资料，不构成服务端长期稳定性或 Flutter 功能验收。

在项目目录运行：

```sh
python3 work/html_investigation_2026-10-09/verify_research.py
python3 work/html_investigation_2026-10-09/inspect_html.py < work/html_investigation_2026-10-09/fixtures/detail-embedded.html
```

解析器只输出结构摘要，不输出正文、用户名、ID、URL 或凭证值。它是受当前样本约束的调查工具，JSON 只接受字面量，既不运行网站 JS，也不是通用 JavaScript 解析器。原始登录 HTML 因隐私约束没有保存，其哈希无法离线重算；浏览器摘要保留了实际采样条件。

本轮没有穷尽全站页面，未调查所有正文 URL 别名、消息／私信 HTML、付费／删除内容分支及旧版登录内容。现有接口和 App 验收结果没有因本次调查被重新确认。无需再为本轮反复登录或修改真实会话。

相关证据：[JS 调用链](frontend-trace-2026-10-09.md)、[此前网页请求](page-capture-2026-10-08.md)。
