# 收到的转发：重新调查

## 最终状态：无法完成，不再跟进

2026-11-29，用户明确决定“标为无法完成，不再追究是否实现”。本项已关闭，移出后续开发与验证清单；不再调查接口、询问实现范围或安排验证。以下内容仅保留为历史调查记录。

2026-11-29：用户在理解原待办含义后要求实施，撤销此前暂缓。本轮先核实来源，尚未修改消息业务或加入猜测接口。

## 官网只读核对

Codex 内置浏览器沿用已有会话，打开 `/at/weibo`。当前官网侧栏仍是@我的、评论、赞、私信、群通知；@我的微博栏目中实际出现多条引用本人原帖的转发，包括转发链。说明这里确有可读取的收到转发样本；不能由这些样本推断此来源覆盖全部收到的转发，尤其是别人转发本人的转发帖、删除／不可见原帖与服务端过滤场景。

没有清理会话、发帖、转发或修改真实数据。未保存正文或真实用户ID作测试样本。

## 保存的官方代码复核

`work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js`，以下为零起始Unicode字符位置，SHA-256 `af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`：

- 4453482：消息路由包括messageAll、atWeibo、atCmt、cmtInbox、cmtOutbox、likeInbox，没有此bundle中的独立收到转发栏目。
- 5005532：`/ajax/statuses/mentions` 的官网选项为全部@微博、关注人，以及 `filter_by_type=1` 的原创微博。没有据此确认可用的转发专用筛选参数。
- 4449665附近的 `handleNodeMessage`：有retweeted_status时文案是“转发了一条微博提及到你”，未核对原帖作者UID。这证明可包含转发提及，不证明都是对本人帖子的转发。
- 4451263附近的 `handleAllMessage`：msg_type=2使用转发形态，动作文案由服务端tips提供；msgList官网栏目为“24小时全部”，尚无实际响应样本或完整收到转发语义证据。
- 移动 `mobile-msg.202b4a2a.js` 将“微博”映射到 `message/mentionsAt`；`mobile-msgsublist.fbf01261.js` 只附page。前端type0/1为微博／评论Tab，不当作服务端转发类型参数。

既有官方采样仍只确认mentions接口及带单条帖子id的repostTimeline。没有把历史SDK里的statuses/to_me线索加入允许列表。

## 历史范围确认

调查期间曾询问是否采用有限覆盖的汇总。用户最终决定关闭本项，因此不再等待范围选择。

## 原生客户端新增调用链证据

用户提供的官方Android16.11.0 APKM静态复核找到：

- `MessageFlowDataSource.java` → `com.sina.weibo.weiyou.g.a.a(Context, GetMessageFlowParam)` → GET `https://api.weibo.cn/2/messageflow/notice` → `MessageFlowList`。主机来自 `utils.bn.cf` 静态初始化，不是猜测地址。
- 专用参数为source、max_id、count、可选filter_id、premise_filter_id、v_p、moduleID=710、uuid、可选ext及附加参数。
- 列表模型解析messages、next_cursor、group_map、filter_version；消息模型解析type、sub_type、id、rid、source_mid、msg_card。尚未确认哪个type/sub_type/filter_id是完整收到转发语义。
- `RequestParam(User)` 使用原生User的gsid/sut/uid；默认isWeiboApi为true，公共参数流水线可写gsid、s、c、from、wm、ua等。这里只记录参数名，没有读取任何真实令牌或追签名密钥。
- 这证明官方调用走原生用户及签名参数流水线，既不证明Cookie兼容，也不能断言服务器一定拒绝Cookie。当前项目仅有网页Cookie会话，没有这套原生认证链；因此找到接口路径仍不足以直接接入。
- `AtMeBlogDataSource.java` 确实调用 `/2/statuses/mentions`，参数模型含count/since_id/max_id/filter_by_type/filter_by_author；没有证明它覆盖完整的收到转发。
- 资源表有“转发了你的微博”标签，但未追到真实渲染引用，不把保留资源当成实际功能证明。

本轮窄范围反汇编暂存于 `/private/tmp/weibo-received-reposts-audit/` 的weiyou-network.txt、message-flow.txt、requestparam.txt、flow-types.txt、datasource-a.txt、at-params.txt；该目录为临时证据，以上关键结论已持久记录。独立代理分别检查网页与APK，结论没有把无搜索命中等同于不存在。

第一次原生地址检查在发送前终止，未取得响应。随后在目标续轮中使用Codex内置浏览器现有会话直接读取该真实地址，服务器返回：

```json
{"errmsg":"校验参数不存在","errno":-200,"errtype":"DEFAULT_ERROR","isblock":false}
```

本次没有提供或猜测source、gsid、s等原生参数，没有读取真实凭据。此结果证明当前直接请求不能取得消息列表，不能据此证明所有Cookie调用方式均被拒绝，也不能据此确认转发消息类型或分页。临时检查页已关闭。

没有把未经确认的路径加入客户端允许列表，也未改消息业务、发真实通知或运行无关编译测试。

调查结束时，原生接口的类型契约及现有会话兼容性仍未确认；完整收件箱未实现。用户随后决定标为无法完成并关闭，不再继续接入或调整范围。

## 历史阻塞复核

原始实施轮及后续两轮均遇到相同条件：没有可验证的完整收到转发协议与可用会话；有限覆盖范围也尚未获得用户选择。当前状态复查确认，网页与APK调查代理均已完成，没有仍在运行的调查或测试可等待；业务代码中没有原生messageflow/gsid接入。上次续轮取得的服务器错误已记录，但不是可用列表或鉴权成功证明。

当时目标标为阻塞、功能未完成。最终按用户决定关闭为“无法完成，不再跟进”，不再重复探测、编译或询问同一问题。
