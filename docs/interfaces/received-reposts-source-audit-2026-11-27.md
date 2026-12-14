# 账号级收到的转发：来源复核（2026-11-27）

2026-11-29最终状态：用户明确要求标为**无法完成，不再跟进**。本项已关闭，调查记录归档；下文为历史证据，不再作为开发或验证待办。详见[调查归档](received-reposts-source-audit-2026-11-29.md)。

## 当时结论

尚未确认可用于本客户端的独立账号级转发消息来源，未实现，不标记完成。现有 @提及与单帖转发列表不替代该能力。此前将此项列为普通功能待办过于确定，应归为接口与产品入口待确认。

## 本次新增证据

- Codex 内置浏览器访问 https://m.weibo.cn/message 跳转到官方登录页，无法进行当前账号的消息分类及响应回读。未读取密码、清理会话或执行账号写操作。
- 复核已保存的官方桌面消息路由：messageAll、atWeibo、atCmt、cmtInbox、cmtOutbox、likeInbox；24小时全部读取 msgList?type=all，不能据此推断它包含独立转发来源。
- 对用户提供的官方 Android16.11.0 APKM 中 base.apk 的 classes*.dex 字符串表作静态路径检查，结果见 work/repost-inbox/official-apk-paths.json。找到 mentions 与单帖转发路径；没有确认独立收到转发路径。DEX 字符串筛查不是调用链证明，也不能证明官方客户端绝对没有这个功能。
- 中文栏目关键词与 repost_to_me/reposts_to_me/statuses/to_me 在这批 DEX 的精确字符串筛查未命中，见 official-apk-terms.json。布局字符串可能在资源表，路径也可能动态拼接，因此此结果不能用于证明不存在。
- 历史开源 SDK 列出 /2/statuses/to_me（https://github.com/vczero/node-weibo），只视作待核实线索。官方 https://open.weibo.com/wiki/2/statuses/to_me 当前没有可读正文；没有确认其语义、可用性和 Cookie 会话兼容性，也没有将它加入客户端允许列表。未借用 SDK 示例凭据或发送猜测请求。

## 实现所需的缺失证据

需要确认官方产品中对应的真实栏目／页面，以及该页面的账号级只读请求、非空响应和分页语义。然后才能决定独立分类的数据模型、定位关系和缓存键；不能先接空入口或将 mentions 的转发子集改名为完整通知。

本次仅保存调查记录，没有修改消息业务代码或增加后台轮询。

APKM SHA-256: 65a2a8f1e4862f663c6b480b051f889bfa2973285570e0249bedf9d98cdb4eee

匹配的转发／提及相关路径：

- `statuses/modify_repost`
- `statuses/repost`
- `/2/comments/mentions`
- `/2/comments/to_me`
- `/2/statuses/mentions`
- `statuses/mentions`
- `/2/hot/repost_daily`
- `/2/like/to_me`
- `/2/statuses/hot_repost_timeline`
- `/2/statuses/mentions_shield`
- `statuses/repost_timeline`

## 用户标记

2026-11-27：用户目前无法使用电脑，无法核对官方对应入口，要求先作标记。状态为「待确认，暂缓」，未实现；保留现有证据，后续取得真实入口与请求证据后继续。
