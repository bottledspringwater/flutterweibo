# 联系人／群远程搜索续页核查（2026-11-30）

## 当前产品决定（2026-12-01）

用户已明确不把联系人／群组搜索做成无限加载的信息流。保留当前查询的一次结果，取消搜索续页开发目标，不再将此项列为未完成或协议阻塞。搜索期间同时停止自动遍历旧会话，隐藏分页入口；清空搜索后恢复普通会话列表分页。以下保留当时的协议调查证据。

## 取消前的协议调查结论（仅归档）

保存的官方前端只展示了固定 `pagecount:20` 的首次搜索，没有找到可验证的远程续页协议。搜索结果列表虽监听滚动到底，其处理函数为空；两处搜索调用均没有下一页、游标或递增 `pagecount` 的逻辑。因此本次不添加推测的 `page`、`cursor` 参数，也不把增大 `pagecount` 当作已验证的续页方式。

这是对以下已保存前端文件的结论，当时尚无足够证据实现续页，不是服务器不支持其他协议的证明。续页现已按用户决定取消，不再要求补充资料或继续调查。

## 来源与定位

只读检查本地文件，没有访问真实消息、建立真实会话或调用线上接口。来源目录：

`/Volumes/1TB-970/MacArchive/Documents/Codex/2026-10-01/codex-2/outputs/weibo_session_probe/work/chat-capability-audit-2026-11-28/`

| 文件 | UTF-8 字节数 | SHA-256 |
| --- | ---: | --- |
| `app.15b59f04.js` | 804059 | `ce520caadfa1448b93e342782fda5d097a9da3e897341d7b0407c6bf90bf65fd` |
| `async-cards.14ff8fad.js` | 87778 | `d2a8e82c6f02c3d73e584704d5f2cc0e2418c8fc2b7d7a596782629ad863290b` |

以下位置均为 **0 起始 UTF-8 字节偏移**，不是 JavaScript 字符索引。片段仅保留相关边界，未输出整行压缩文件。

### 搜索路由

`app.15b59f04.js`，字节偏移 **43699**（定位到 `messageboxsearch`）：

```js
K=function(t){return s.a.get("/webim/2/direct_messages/messageboxsearch.json?types=contact,group",t).then((function(t){return t.data}))}
```

`msgsearch` 导出对应 `K`。另一个 `msgboxsearch` 导出对应同一路径不带 `types` 的包装函数 `R`，但文件中只有导出声明，没有调用位置，不能据此得出另一套续页协议。

### 输入搜索：固定请求大小

`app.15b59f04.js`，字节偏移 **364882**（定位到 `key:r`）：

```js
change:function(t){var e=this,r=t.target.value;if(this.exsearch(r),r){var n={params:{key:r,pagecount:20}};o["a"].msgsearch(n).then((function(t){if(t){var r={contacts:t.contacts,groups:t.groups};e.exsearchlist(r)}}))}}
```

### 选择器搜索：仍为固定请求大小

`app.15b59f04.js`，字节偏移 **606841**（定位到 `key:t`）：

```js
var n={params:{key:t,pagecount:20}};o["a"].msgsearch(n).then((function(t){if(t){var r={contacts:t.contacts,groups:t.groups};if(r.contacts.total_num){var n=r.contacts.contact_result_list;e.api_user=e.resolveUserList(n)}else e.api_user=[];if(r.groups.total_num){var i=(r.groups.group_member_result_list||[]).concat(r.groups.group_result_list||[]);e.api_group=e.resolveUserList(i)}else e.api_group=[]}}))
```

这里使用 `total_num` 判断是否有结果，结果数组直接替换；未看到用总数推导或发送后续请求。

### 搜索滚动到底：空处理函数

搜索列表的滚动绑定位于 `app.15b59f04.js`，字节偏移 **456559**：

```js
on:{"vertical-end":t.scrollToBottom}
```

对应搜索列表组件方法位于字节偏移 **459740**：

```js
scrollToBottom:function(){}
```

同一文件其他列表也有同名方法；此处根据 `searchlist`、`searchobj.contactlist`、`searchobj.grouplist` 及所属组件边界定位，未把消息历史列表的滚动逻辑视作搜索协议。

### 结果状态：替换而非追加

`app.15b59f04.js`，字节偏移 **70372**：

```js
exsearchlist:function(t,e){var r=e.contacts,i=e.groups;if(r&&r.contact_result_list?n["default"].set(t.searchobj,"contactlist",r.contact_result_list):n["default"].set(t.searchobj,"contactlist",[]),i){var o=[];i.group_result_list&&(o=o.concat(i.group_result_list)),i.group_member_result_list&&(o=o.concat(i.group_member_result_list)),n["default"].set(t.searchobj,"grouplist",o)}}
```

## 检查覆盖与现有实现

对两个完整脚本检索 `messageboxsearch`、`msgsearch`、`msgboxsearch`、`pagecount` 及搜索状态消费位置：

- `app.15b59f04.js` 中 `msgsearch` 共三处：一处导出、上述两处调用；`pagecount` 仅上述两处。`msgboxsearch` 仅一处导出。
- `async-cards.14ff8fad.js` 没有上述关键词，也没有联系人／群搜索结果字段或搜索状态引用。
- 未发现可用于实现后续请求的请求参数、可继续的响应进度或终止规则。

现有 `lib/messages/chat_remote_api.dart` 已按已知契约发送 `key`、`pagecount=20`、`types=contact,group`，解析两类群结果并去重，且通过 `is_members.json` 再确认成员身份。搜索命中本身不授权打开非成员群的私有记录。

现有 `test/chat_remote_api_test.dart` 已覆盖精确搜索参数、联系人／群身份区分、重复项、群成员确认、空查询、异常响应、模糊成员标志及账号过期后的迟到响应。本次没有新增仅重复这些断言的测试，也没有修改生产搜索行为。该核查不需要为未实现、未验证的续页协议编造 RED/GREEN 测试。

## 2026-12-01 再核对

重新检查归档的 73 个官方脚本（10,498,384 字节），仍仅原 WebIM 脚本命中搜索协议，SHA-256 与上述来源一致，没有新增续页依据。Codex 内置浏览器再次因 helper 缺失而无法启动，未创建可等待的浏览器任务，也未改用其他浏览器或读取凭证。当前鉴权导出与搜索契约 40 项回归通过；当时搜索续页未实现；后来按用户决定取消，不再计划接入。

## 2026-12-01 浏览器恢复后实测

已查明此前启动失败来自本聊天最初的工作目录不存在，而不是 helper 二进制丢失。仅重建空目录 `/Users/yu/Documents/Codex/2026-10-01/codex-2` 后，Codex 内置浏览器成功启动并沿用已登录微博会话；实际开发项目仍在 `/Users/yu/Documents/Codex/weibo-client`，未搬动项目、修改应用二进制或读取登录凭证。

从微博消息页进入官网私信，当前加载主脚本 URL 为 `https://h5.sinaimg.cn/m/pcweibochat/js/app.15b59f04.js`，与保存源码的版本名一致。搜索 `a` 显示20个联系人、3个群，滚动到列表最底部没有新增可见结果，也没有更多结果入口。测试未打开具体会话、发送消息或建立群聊。

此观察确认官网当前可见行为仍为首批列表，不能据此断言服务器不支持其他协议。当前浏览器只提供页面／控制台读取，没有暴露网络响应捕获能力。按已知路由尝试浏览器直接访问首批搜索接口（含官网公共 source 参数），返回错误10012「服务异常」，没有取得成功的响应体或续页字段；不能将导航请求错误解释为接口不存在，也不能绕过浏览器限制读取凭证或发明分页参数。

取消前曾以真实续页参数、进度和终止语义作为完成条件；该条件现已随功能取消，不是当前待办。已有40项回归只证明当时鉴权导出和单次搜索契约，不代表实现了续页。

## 决定落实

只在 ChatInbox 非搜索状态启用会话列表 AutoPagination 和 PaginationFooter。远程搜索继续使用已确认的单次 pagecount=20 请求，保留账号／群成员保护、防抖、旧结果丢弃和失败重试。聊天消息历史自动续页保持原有行为。回归场景覆盖搜索滚到底不额外取会话页、远程只请求一次，以及清空搜索后普通列表恢复续页。
