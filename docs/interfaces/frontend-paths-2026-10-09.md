# 前端源码候选路径清单

日期：2026-10-09；383 个去重 host + path 候选。包含静态地址、动态模板、拼接片段、监控和写入路径；不能等同 383 个可用功能或已验证接口。方法为词法／AST 线索，CONFIG_ONLY 表示配置，UNKNOWN 表示未从该位置确定。仅在重点调用链中完成语义追踪。

“历史 GET”仅说明同路径在 2026-10-08 的网页报告中出现，不保证当前账号、参数变体或 App 可用。当前表格没有批量请求这些地址。

| ID | 主机／候选路径 | 源码方法线索 | 调用者／位置 | 历史 GET |
| --- | --- | --- | --- | --- |
| P001 | api.weibo.com /2/oauth2/authorize | UNKNOWN | D1 → _ → oauth；[desktop-SuperTopicManage-DvPa-zDF.js:1:10570](../../work/frontend_trace_2026-10-09/sources/desktop-SuperTopicManage-DvPa-zDF.js#L1) | 未关联 |
| P002 | api.weibo.com /chat/ | UNKNOWN | setup → Tt；[desktop-index-Xve1TSN5.js:344:38913](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P003 | m.weibo.cn /api/attitudes/create | UNKNOWN, POST | a020 → like；[mobile-collect-main-profile-statusLite.92322f35.js:1:3093](../../work/frontend_trace_2026-10-09/sources/mobile-collect-main-profile-statusLite.92322f35.js#L1) | 未关联 |
| P004 | m.weibo.cn /api/attitudes/destroy | UNKNOWN, POST | a020 → like；[mobile-collect-main-profile-statusLite.92322f35.js:1:3069](../../work/frontend_trace_2026-10-09/sources/mobile-collect-main-profile-statusLite.92322f35.js#L1) | 未关联 |
| P005 | m.weibo.cn /api/attitudes/show | UNKNOWN | ad74；[mobile-statusLite.573aed89.js:1:15721](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 同路径出现 |
| P006 | m.weibo.cn /api/captcha/show | UNKNOWN | <callback> → t → <callback>；[mobile-app.e5a067e2.js:1:17433](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1) | 未关联 |
| P007 | m.weibo.cn /api/chat/list | UNKNOWN | 3f14 → getMsg；[mobile-chat.5eca4190.js:1:14880](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P008 | m.weibo.cn /api/chat/send | UNKNOWN | 3f14 → sendMsg；[mobile-chat.5eca4190.js:1:17301](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P009 | m.weibo.cn /api/chat/upload | POST | 3f14 → onUploadImage；[mobile-chat.5eca4190.js:1:18966](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P010 | m.weibo.cn /api/comments/create | UNKNOWN | 155c → pubinfo；[mobile-composer.b7cc9913.js:1:6541](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P011 | m.weibo.cn /api/comments/reply | UNKNOWN | 155c → pubinfo；[mobile-composer.b7cc9913.js:1:6583](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P012 | m.weibo.cn /api/config | GET | 56d7 → te → refreshConfigCtrl；[mobile-app.e5a067e2.js:1:28990](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1) | 同路径出现 |
| P013 | m.weibo.cn /api/config/list | GET | 362c → getTabGroup；[mobile-main.b53719c4.js:1:33298](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 未关联 |
| P014 | m.weibo.cn /api/container/getFragment | UNKNOWN | 6bba → created；[mobile-profile.f4dbdcf9.js:1:51299](../../work/frontend_trace_2026-10-09/sources/mobile-profile.f4dbdcf9.js#L1) | 未关联 |
| P015 | m.weibo.cn /api/container/getIndex | CONFIG_ONLY, UNKNOWN | 0c03 → data；[mobile-collect.58de57ec.js:1:333](../../work/frontend_trace_2026-10-09/sources/mobile-collect.58de57ec.js#L1) | 同路径出现 |
| P016 | m.weibo.cn /api/container/getSecond | UNKNOWN | 2048 → next；[mobile-page.2384b881.js:1:32241](../../work/frontend_trace_2026-10-09/sources/mobile-page.2384b881.js#L1) | 未关联 |
| P017 | m.weibo.cn /api/container/setFragment | POST | 8997 → send；[mobile-page.2384b881.js:1:89589](../../work/frontend_trace_2026-10-09/sources/mobile-page.2384b881.js#L1) | 未关联 |
| P018 | m.weibo.cn /api/feed/trendtop | UNKNOWN | 362c → p；[mobile-main.b53719c4.js:1:31612](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 同路径出现 |
| P019 | m.weibo.cn /api/friendships/create | POST | 3b25 → follow；[mobile-collect-main-page-profile-statusLite.e90e10b5.js:1:20347](../../work/frontend_trace_2026-10-09/sources/mobile-collect-main-page-profile-statusLite.e90e10b5.js#L1) | 未关联 |
| P020 | m.weibo.cn /api/friendships/destory | POST | aff7 → unfollow → <callback>；[mobile-collect-main-page-profile-statusLite.e90e10b5.js:1:72678](../../work/frontend_trace_2026-10-09/sources/mobile-collect-main-page-profile-statusLite.e90e10b5.js#L1) | 未关联 |
| P021 | m.weibo.cn /api/friendships/friends | GET | 1192 → getContactList；[mobile-composer-miniComposer.0edb042d.js:1:7296](../../work/frontend_trace_2026-10-09/sources/mobile-composer-miniComposer.0edb042d.js#L1) | 未关联 |
| P022 | m.weibo.cn /api/groupchat/list | UNKNOWN | 3f14 → getMsg；[mobile-chat.5eca4190.js:1:14859](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P023 | m.weibo.cn /api/groupchat/quite | POST | showGroupInfo → method → <callback>；[mobile-chat.5eca4190.js:1:20418](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P024 | m.weibo.cn /api/groupchat/send | UNKNOWN | 3f14 → sendMsg；[mobile-chat.5eca4190.js:1:17280](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P025 | m.weibo.cn /api/likes/byme | CONFIG_ONLY | 0c03 → data；[mobile-collect.58de57ec.js:1:290](../../work/frontend_trace_2026-10-09/sources/mobile-collect.58de57ec.js#L1) | 未关联 |
| P026 | m.weibo.cn /api/likes/destroy | POST, UNKNOWN | c8f3 → msgItem → method；[mobile-msgsublist.fbf01261.js:1:7940](../../work/frontend_trace_2026-10-09/sources/mobile-msgsublist.fbf01261.js#L1) | 未关联 |
| P027 | m.weibo.cn /api/likes/update | POST, UNKNOWN | c8f3 → msgItem → method；[mobile-msgsublist.fbf01261.js:1:7960](../../work/frontend_trace_2026-10-09/sources/mobile-msgsublist.fbf01261.js#L1) | 未关联 |
| P028 | m.weibo.cn /api/login/sendsms | POST | 3406 → handleVerificationCode；[mobile-smsLogin.5c310e3d.js:1:10893](../../work/frontend_trace_2026-10-09/sources/mobile-smsLogin.5c310e3d.js#L1) | 未关联 |
| P029 | m.weibo.cn /api/login/smsLogin | UNKNOWN | 3406 → confirmSmsCode；[mobile-smsLogin.5c310e3d.js:1:11429](../../work/frontend_trace_2026-10-09/sources/mobile-smsLogin.5c310e3d.js#L1) | 未关联 |
| P030 | m.weibo.cn /api/login/smsReg | UNKNOWN | 3406 → confirmSmsCode；[mobile-smsLogin.5c310e3d.js:1:11451](../../work/frontend_trace_2026-10-09/sources/mobile-smsLogin.5c310e3d.js#L1) | 未关联 |
| P031 | m.weibo.cn /api/remind/unread | GET | 56d7 → unreadAction → e；[mobile-app.e5a067e2.js:1:18119](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1) | 同路径出现 |
| P032 | m.weibo.cn /api/scheme | UNKNOWN | resetUrl；[desktop-index-Xve1TSN5.js:573:45480](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L573) | 未关联 |
| P033 | m.weibo.cn /api/search/atusers | GET | 1192 → getSearchList；[mobile-composer-miniComposer.0edb042d.js:1:6928](../../work/frontend_trace_2026-10-09/sources/mobile-composer-miniComposer.0edb042d.js#L1) | 未关联 |
| P034 | m.weibo.cn /api/search/suggest | GET | 889b → <callback>；[mobile-search.fb27c56b.js:1:9443](../../work/frontend_trace_2026-10-09/sources/mobile-search.fb27c56b.js#L1) | 未关联 |
| P035 | m.weibo.cn /api/search/users | GET | 1192 → getGlobalSearchList；[mobile-composer-miniComposer.0edb042d.js:1:6652](../../work/frontend_trace_2026-10-09/sources/mobile-composer-miniComposer.0edb042d.js#L1) | 未关联 |
| P036 | m.weibo.cn /api/statuses/ | UNKNOWN | 0322 → gomore → method；[mobile-collect-main-page-profile-statusLite.e90e10b5.js:1:2741](../../work/frontend_trace_2026-10-09/sources/mobile-collect-main-page-profile-statusLite.e90e10b5.js#L1) | 未关联 |
| P037 | m.weibo.cn /api/statuses/repost | UNKNOWN | 155c → pubinfo；[mobile-composer.b7cc9913.js:1:6500](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P038 | m.weibo.cn /api/statuses/repostTimeline | UNKNOWN | ad74；[mobile-statusLite.573aed89.js:1:15655](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 同路径出现 |
| P039 | m.weibo.cn /api/statuses/update | UNKNOWN | 155c → pubinfo；[mobile-composer.b7cc9913.js:1:6459](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P040 | m.weibo.cn /api/statuses/uploadPic | POST | 9a97 → sendImage；[mobile-composer.b7cc9913.js:1:30690](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P041 | m.weibo.cn /api/suggest/hotspot | GET | a42a → getTopicList；[mobile-composer.b7cc9913.js:1:33820](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P042 | m.weibo.cn /api/suggest/shotspot | GET | a42a → getSearchList；[mobile-composer.b7cc9913.js:1:33570](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P043 | m.weibo.cn /api/users/show | GET | 3f14 → getUserInfo；[mobile-chat.5eca4190.js:1:19626](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P044 | m.weibo.cn /api/weixin | GET | 2048 → wxShare；[mobile-page.2384b881.js:1:28400](../../work/frontend_trace_2026-10-09/sources/mobile-page.2384b881.js#L1) | 未关联 |
| P045 | m.weibo.cn /comments/destroy | POST | cmtItem → method → <callback>；[mobile-statusLite.573aed89.js:1:33218](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 未关联 |
| P046 | m.weibo.cn /comments/hotflow | UNKNOWN | ad74；[mobile-statusLite.573aed89.js:1:15693](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 同路径出现 |
| P047 | m.weibo.cn /comments/hotFlowChild | GET | d427 → firstGetSecCommentData；[mobile-statusLite.573aed89.js:1:30455](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 未关联 |
| P048 | m.weibo.cn /container/getIndex | GET | 2d3b → created；[mobile-search.fb27c56b.js:1:2262](../../work/frontend_trace_2026-10-09/sources/mobile-search.fb27c56b.js#L1) | 未关联 |
| P049 | m.weibo.cn /feed/circle | CONFIG_ONLY | 362c → getTabGroup → <callback>；[mobile-main.b53719c4.js:1:33621](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 同路径出现 |
| P050 | m.weibo.cn /feed/friends | CONFIG_ONLY | 362c → getTabGroup → <callback>；[mobile-main.b53719c4.js:1:33553](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 同路径出现 |
| P051 | m.weibo.cn /feed/group | UNKNOWN | 362c → f → <callback>；[mobile-main.b53719c4.js:1:31789](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 同路径出现 |
| P052 | m.weibo.cn /feed/private | CONFIG_ONLY | 362c → getTabGroup → <callback>；[mobile-main.b53719c4.js:1:33690](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 同路径出现 |
| P053 | m.weibo.cn /friendships/ | UNKNOWN | 1395 → groupsMemberBatch → <callback>；[mobile-main.b53719c4.js:1:9398](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 未关联 |
| P054 | m.weibo.cn /friendships/groups | GET | 1395 → openGroupLists；[mobile-main.b53719c4.js:1:8807](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 同路径出现 |
| P055 | m.weibo.cn /friendships/groupscreate | POST | 1395 → createGroup → <callback>；[mobile-main.b53719c4.js:1:8385](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 未关联 |
| P056 | m.weibo.cn /friendships/remarkUpdate | POST | 1395 → setRemark → <callback>；[mobile-main.b53719c4.js:1:9884](../../work/frontend_trace_2026-10-09/sources/mobile-main.b53719c4.js#L1) | 未关联 |
| P057 | m.weibo.cn /message/atme | UNKNOWN | c02f → data；[mobile-msglist.313c1782.js:1:3822](../../work/frontend_trace_2026-10-09/sources/mobile-msglist.313c1782.js#L1) | 未关联 |
| P058 | m.weibo.cn /message/attitude | CONFIG_ONLY | de5a → data；[mobile-msg.202b4a2a.js:1:511](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1) | 同路径出现 |
| P059 | m.weibo.cn /message/chat | UNKNOWN | e633 → onHref；[mobile-msglist.313c1782.js:1:6354](../../work/frontend_trace_2026-10-09/sources/mobile-msglist.313c1782.js#L1) | 未关联 |
| P060 | m.weibo.cn /message/cmt | CONFIG_ONLY | de5a → data；[mobile-msg.202b4a2a.js:1:325](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1) | 同路径出现 |
| P061 | m.weibo.cn /message/cmts | UNKNOWN | c02f → data；[mobile-msglist.313c1782.js:1:3902](../../work/frontend_trace_2026-10-09/sources/mobile-msglist.313c1782.js#L1) | 未关联 |
| P062 | m.weibo.cn /message/like | UNKNOWN | c02f → data；[mobile-msglist.313c1782.js:1:3983](../../work/frontend_trace_2026-10-09/sources/mobile-msglist.313c1782.js#L1) | 未关联 |
| P063 | m.weibo.cn /message/mentionsAt | CONFIG_ONLY | de5a → data；[mobile-msg.202b4a2a.js:1:414](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1) | 同路径出现 |
| P064 | m.weibo.cn /message/mentionsCmt | CONFIG_ONLY | de5a → data；[mobile-msg.202b4a2a.js:1:459](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1) | 同路径出现 |
| P065 | m.weibo.cn /message/msglist | GET | c02f → load；[mobile-msglist.313c1782.js:1:4728](../../work/frontend_trace_2026-10-09/sources/mobile-msglist.313c1782.js#L1) | 同路径出现 |
| P066 | m.weibo.cn /message/myCmt | CONFIG_ONLY | de5a → data；[mobile-msg.202b4a2a.js:1:367](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1) | 同路径出现 |
| P067 | m.weibo.cn /message/notelist | CONFIG_ONLY | de5a → data；[mobile-msg.202b4a2a.js:1:567](../../work/frontend_trace_2026-10-09/sources/mobile-msg.202b4a2a.js#L1) | 同路径出现 |
| P068 | m.weibo.cn /message/notes | UNKNOWN | c02f → data；[mobile-msglist.313c1782.js:1:4048](../../work/frontend_trace_2026-10-09/sources/mobile-msglist.313c1782.js#L1) | 未关联 |
| P069 | m.weibo.cn /profile/ | UNKNOWN | 1451 → gotoProfile；[mobile-chat.5eca4190.js:1:4756](../../work/frontend_trace_2026-10-09/sources/mobile-chat.5eca4190.js#L1) | 未关联 |
| P070 | m.weibo.cn /profile/:uid(\d+) | UNKNOWN | a18c；[mobile-app.e5a067e2.js:1:43321](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1) | 未关联 |
| P071 | m.weibo.cn /profile/delMyblog | POST | gomore → method → <callback>；[mobile-collect-main-page-profile-statusLite.e90e10b5.js:1:1583](../../work/frontend_trace_2026-10-09/sources/mobile-collect-main-page-profile-statusLite.e90e10b5.js#L1) | 未关联 |
| P072 | m.weibo.cn /profile/info | GET | c66d → getInfo；[mobile-profile.f4dbdcf9.js:1:111451](../../work/frontend_trace_2026-10-09/sources/mobile-profile.f4dbdcf9.js#L1) | 同路径出现 |
| P073 | m.weibo.cn /status/:id | UNKNOWN | a18c；[mobile-app.e5a067e2.js:1:42898](../../work/frontend_trace_2026-10-09/sources/mobile-app.e5a067e2.js#L1) | 未关联 |
| P074 | m.weibo.cn /status/baiduad | GET | a015 → created；[mobile-statusLite.573aed89.js:1:10336](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 未关联 |
| P075 | m.weibo.cn /status/banner | GET | 5c4c → created；[mobile-statusLite.573aed89.js:1:803](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 未关联 |
| P076 | m.weibo.cn /statuses/extend | GET | 7bc1 → spreadLongText；[mobile-statusLite.573aed89.js:1:5285](../../work/frontend_trace_2026-10-09/sources/mobile-statusLite.573aed89.js#L1) | 未关联 |
| P077 | m.weibo.cn /statuses/show | GET | 155c → created；[mobile-composer.b7cc9913.js:1:5253](../../work/frontend_trace_2026-10-09/sources/mobile-composer.b7cc9913.js#L1) | 未关联 |
| P078 | m.weibo.cn /users/ | UNKNOWN | f5c3 → s；[mobile-profile.f4dbdcf9.js:1:143934](../../work/frontend_trace_2026-10-09/sources/mobile-profile.f4dbdcf9.js#L1) | 未关联 |
| P079 | multimedia.api.weibo.com /2/multimedia/post_log.json | POST | requireDist → push；[desktop-index-Xve1TSN5.js:364:44615](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L364) | 未关联 |
| P080 | multimedia.api.weibo.com /2/multimedia/user/play_history/report.json | UNKNOWN | constructor → <callback>；[desktop-index-Xve1TSN5.js:477:11920](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L477) | 未关联 |
| P081 | passport.weibo.com /sso/signin | UNKNOWN | ；[desktop-index-Xve1TSN5.js:33:28021](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P082 | picupload.weibo.com /interface/pic_upload.php | UNKNOWN | uploadWithFile$1 → <callback>；[desktop-index-Xve1TSN5.js:775:244724](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P083 | picupload.weibo.com /interface/upload.php | UNKNOWN | requireDist → Iu → <callback>；[desktop-index-Xve1TSN5.js:364:49200](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L364) | 未关联 |
| P084 | rm.api.weibo.com /2/remind/push_count.json | GET(JSONP), UNKNOWN | useEntry → <callback> → o；[desktop-index-Xve1TSN5.js:775:321856](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P085 | weibo.com /ajax/account/avatarUpload | POST | ok → <callback>；[desktop-index-Xve1TSN5.js:767:39963](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P086 | weibo.com /ajax/approval/comments | UNKNOWN | getCommentList；[desktop-ApprovalComment-CGaV0c7Z.js:1:4191](../../work/frontend_trace_2026-10-09/sources/desktop-ApprovalComment-CGaV0c7Z.js#L1) | 未关联 |
| P087 | weibo.com /ajax/approval/filters_status | UNKNOWN | getIgnoreUserInfo；[desktop-ApprovalComment-CGaV0c7Z.js:1:7733](../../work/frontend_trace_2026-10-09/sources/desktop-ApprovalComment-CGaV0c7Z.js#L1) | 未关联 |
| P088 | weibo.com /ajax/approval/list | UNKNOWN | getList；[desktop-index-Xve1TSN5.js:573:34271](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L573) | 未关联 |
| P089 | weibo.com /ajax/approval/statuses | GET | setup → H；[desktop-Approval-DDUU6CPo.js:1:3375](../../work/frontend_trace_2026-10-09/sources/desktop-Approval-DDUU6CPo.js#L1) | 未关联 |
| P090 | weibo.com /ajax/approval/update_comment_state | POST | toCheck；[desktop-index-Xve1TSN5.js:573:9939](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L573) | 未关联 |
| P091 | weibo.com /ajax/approval/update_status_state | POST | approvalCommentAction；[desktop-index-Xve1TSN5.js:662:126817](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P092 | weibo.com /ajax/approval/updateAiAssistant | POST | aiApprovalCommentAction；[desktop-index-Xve1TSN5.js:662:125876](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P093 | weibo.com /ajax/changekey | POST | closeBubble；[desktop-index-Xve1TSN5.js:371:8854](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P094 | weibo.com /ajax/comments/create | UNKNOWN | install → <callback> → <callback>；[desktop-index-Xve1TSN5.js:775:325486](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P095 | weibo.com /ajax/comments/mentions | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:354513](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P096 | weibo.com /ajax/comments/reply | UNKNOWN | install → <callback> → <callback>；[desktop-index-Xve1TSN5.js:775:325526](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P097 | weibo.com /ajax/common/download | UNKNOWN | download → <callback>；[desktop-index-Xve1TSN5.js:775:167651](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P098 | weibo.com /ajax/common/getCopyright | GET | setup → ft；[desktop-index-Xve1TSN5.js:670:264935](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P099 | weibo.com /ajax/config/get_config | GET | useHeartbeatPacket → o；[desktop-index-Xve1TSN5.js:775:320075](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 同路径出现 |
| P100 | weibo.com /ajax/evaluation/query | GET | get；[desktop-index-Xve1TSN5.js:369:48158](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L369) | 未关联 |
| P101 | weibo.com /ajax/evaluation/tab_search | GET | getChannel；[desktop-index-Xve1TSN5.js:369:47218](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L369) | 未关联 |
| P102 | weibo.com /ajax/favorites/all_fav | GET, UNKNOWN | useCollectFav → u；[desktop-index-Xve1TSN5.js:28:15146](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L28) | 同路径出现 |
| P103 | weibo.com /ajax/favorites/show | GET | useCollectFav → d；[desktop-index-Xve1TSN5.js:28:15240](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L28) | 未关联 |
| P104 | weibo.com /ajax/favorites/tags | GET | d → yt → <callback>；[desktop-index-Xve1TSN5.js:28:15491](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L28) | 同路径出现 |
| P105 | weibo.com /ajax/favorites/tags/destroy_batch | POST | useCollectFav → xe；[desktop-index-Xve1TSN5.js:28:16127](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L28) | 未关联 |
| P106 | weibo.com /ajax/favorites/tags/update | POST | useCollectFav → R；[desktop-index-Xve1TSN5.js:28:16060](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L28) | 未关联 |
| P107 | weibo.com /ajax/favorites/tags/update_batch | POST | setup → action → <callback>；[desktop-index-Xve1TSN5.js:749:39136](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P108 | weibo.com /ajax/feed/allGroups | UNKNOWN, GET, CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:137246](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P109 | weibo.com /ajax/feed/closeAdTip | POST | setup → c；[desktop-index-Xve1TSN5.js:670:141768](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P110 | weibo.com /ajax/feed/friendstimeline | UNKNOWN | formatGroup → <callback>；[desktop-index-Xve1TSN5.js:772:108772](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772) | 同路径出现 |
| P111 | weibo.com /ajax/feed/getTipsAd | GET | setup → mt；[desktop-index-Xve1TSN5.js:670:81850](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P112 | weibo.com /ajax/feed/groupstimeline | UNKNOWN | formatGroup → <callback>；[desktop-index-Xve1TSN5.js:772:108803](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772) | 同路径出现 |
| P113 | weibo.com /ajax/feed/hottimeline | UNKNOWN | formatGroupData；[desktop-index-Xve1TSN5.js:670:291100](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P114 | weibo.com /ajax/feed/menuback | POST | menuBack；[desktop-index-Xve1TSN5.js:670:1523](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P115 | weibo.com /ajax/feed/reportTipsAd | POST | setup → gt；[desktop-index-Xve1TSN5.js:670:81641](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P116 | weibo.com /ajax/feed/throwbatch | POST | throwBatch；[desktop-index-Xve1TSN5.js:572:25754](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P117 | weibo.com /ajax/feed/unreadfriendstimeline | UNKNOWN | ；[desktop-index-Xve1TSN5.js:670:137269](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P118 | weibo.com /ajax/friendships/create | UNKNOWN, POST | ；[desktop-index-Xve1TSN5.js:572:53048](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P119 | weibo.com /ajax/friendships/destory | POST, UNKNOWN | unfollow → action；[desktop-index-Xve1TSN5.js:344:31808](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P120 | weibo.com /ajax/friendships/fanslistRecom | GET | setup → ot；[desktop-index-Xve1TSN5.js:670:186180](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P121 | weibo.com /ajax/friendships/friends | UNKNOWN, GET | fetchData；[desktop-index-Xve1TSN5.js:706:79174](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 同路径出现 |
| P122 | weibo.com /ajax/friendships/remarkUpdate | POST | setRemark → action；[desktop-index-Xve1TSN5.js:344:32306](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P123 | weibo.com /ajax/friendships/specialAdd | UNKNOWN | updateSpecialFo；[desktop-index-Xve1TSN5.js:344:32756](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P124 | weibo.com /ajax/friendships/specialDestory | UNKNOWN | updateSpecialFo；[desktop-index-Xve1TSN5.js:344:32671](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P125 | weibo.com /ajax/getSpaConfig | GET | <callback> → <callback> → <callback>；[desktop-index-Xve1TSN5.js:775:322349](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P126 | weibo.com /ajax/log/action | UNKNOWN, GET | actionLog；[desktop-index-Xve1TSN5.js:371:42440](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P127 | weibo.com /ajax/log/adProfileClick | GET | profileADLog；[desktop-index-Xve1TSN5.js:572:26071](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P128 | weibo.com /ajax/log/aiAudioUploadLog | UNKNOWN | ；[desktop-index-Xve1TSN5.js:371:4916](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P129 | weibo.com /ajax/log/detector | UNKNOWN | ；[desktop-index-Xve1TSN5.js:381:77755](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P130 | weibo.com /ajax/log/detectVideoCodecSupport | GET | useDetect → <callback>；[desktop-index-Xve1TSN5.js:775:319583](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P131 | weibo.com /ajax/log/h5playlog | POST | constructor → <callback> → <callback>；[desktop-index-Xve1TSN5.js:553:19350](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L553) | 未关联 |
| P132 | weibo.com /ajax/log/publisher | UNKNOWN | ；[desktop-index-Xve1TSN5.js:381:77241](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P133 | weibo.com /ajax/log/read | UNKNOWN | ；[desktop-index-Xve1TSN5.js:775:307898](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P134 | weibo.com /ajax/log/rum | UNKNOWN | sendLog$2；[desktop-index-Xve1TSN5.js:347:54071](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L347) | 未关联 |
| P135 | weibo.com /ajax/log/sendAudioLog | POST, UNKNOWN | constructor → <callback>；[desktop-index-Xve1TSN5.js:439:7592](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L439) | 未关联 |
| P136 | weibo.com /ajax/log/videoRt | UNKNOWN | constructor → <callback>；[desktop-index-Xve1TSN5.js:559:6461](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L559) | 未关联 |
| P137 | weibo.com /ajax/manage/menus | GET | getMenus；[desktop-MngNav-DDFv7UCG.js:1:1072](../../work/frontend_trace_2026-10-09/sources/desktop-MngNav-DDFv7UCG.js#L1) | 未关联 |
| P138 | weibo.com /ajax/mblog/${o[c]} | GET | suggest；[desktop-index-Xve1TSN5.js:786:97094](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L786) | 未关联 |
| P139 | weibo.com /ajax/mblog/${r[o]} | GET | suggest；[desktop-index-Xve1TSN5.js:344:72398](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P140 | weibo.com /ajax/mblog/attention | GET | setup → j；[desktop-CoCreation-BO8TQ9jh.js:27:17161](../../work/frontend_trace_2026-10-09/sources/desktop-CoCreation-BO8TQ9jh.js#L27) | 未关联 |
| P141 | weibo.com /ajax/mblog/querygroup | GET | visibleChange；[desktop-index-Xve1TSN5.js:371:18557](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P142 | weibo.com /ajax/message/apply_check | POST | applyCheck；[desktop-index-Xve1TSN5.js:670:353542](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P143 | weibo.com /ajax/message/attitudes | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:355224](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P144 | weibo.com /ajax/message/cmt | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:354861](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P145 | weibo.com /ajax/message/msgList | CONFIG_ONLY, GET, UNKNOWN | ；[desktop-index-Xve1TSN5.js:670:353904](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P146 | weibo.com /ajax/message/myCmt | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:355107](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P147 | weibo.com /ajax/message/query_sys_messages | GET | getGroupMessages；[desktop-index-Xve1TSN5.js:670:353444](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P148 | weibo.com /ajax/message/remind | POST | useClearRemind → c；[desktop-index-Xve1TSN5.js:722:21932](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L722) | 未关联 |
| P149 | weibo.com /ajax/message/summary | GET | getSummary；[desktop-index-Xve1TSN5.js:670:353630](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P150 | weibo.com /ajax/message/unreadHint | GET | updateUnredCount；[desktop-index-Xve1TSN5.js:772:110049](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772) | 同路径出现 |
| P151 | weibo.com /ajax/mng/evaluation/add_goods | POST | ok；[desktop-index-8cswXS5L.js:5:30597](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P152 | weibo.com /ajax/mng/evaluation/candidate | UNKNOWN | check；[desktop-index-8cswXS5L.js:1:9033](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L1) | 未关联 |
| P153 | weibo.com /ajax/mng/evaluation/change_candidate | GET | changeCandidate；[desktop-index-8cswXS5L.js:5:364](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P154 | weibo.com /ajax/mng/evaluation/company_code | GET | getCompanyCode；[desktop-index-8cswXS5L.js:15:6240](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L15) | 未关联 |
| P155 | weibo.com /ajax/mng/evaluation/create_activity | POST | publish；[desktop-index-8cswXS5L.js:5:21536](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P156 | weibo.com /ajax/mng/evaluation/create_group | POST | createGroup；[desktop-index-8cswXS5L.js:15:5895](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L15) | 未关联 |
| P157 | weibo.com /ajax/mng/evaluation/draw_activity | POST | publish → action；[desktop-index-8cswXS5L.js:5:46](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P158 | weibo.com /ajax/mng/evaluation/export_express | UNKNOWN | hr → <callback>；[desktop-index-8cswXS5L.js:15:7761](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L15) | 未关联 |
| P159 | weibo.com /ajax/mng/evaluation/express_detail | POST | showDetail；[desktop-index-8cswXS5L.js:11:8800](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L11) | 未关联 |
| P160 | weibo.com /ajax/mng/evaluation/goods_category | GET | get；[desktop-index-8cswXS5L.js:5:30807](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P161 | weibo.com /ajax/mng/evaluation/import_express | POST | change；[desktop-index-8cswXS5L.js:15:5386](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L15) | 未关联 |
| P162 | weibo.com /ajax/mng/evaluation/manage_activity | UNKNOWN | data；[desktop-index-8cswXS5L.js:5:4801](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P163 | weibo.com /ajax/mng/evaluation/search_goods | UNKNOWN | data；[desktop-index-8cswXS5L.js:5:43129](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L5) | 未关联 |
| P164 | weibo.com /ajax/mng/evaluation/send | POST | saveAction；[desktop-index-8cswXS5L.js:15:249](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L15) | 未关联 |
| P165 | weibo.com /ajax/mng/evaluation/user_list | UNKNOWN | data；[desktop-index-8cswXS5L.js:1:8476](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L1) | 未关联 |
| P166 | weibo.com /ajax/mng/evaluation/winner_list | UNKNOWN | data；[desktop-index-8cswXS5L.js:15:5071](../../work/frontend_trace_2026-10-09/sources/desktop-index-8cswXS5L.js#L15) | 未关联 |
| P167 | weibo.com /ajax/monograph/list | GET | setup → ct；[desktop-index-Xve1TSN5.js:375:30667](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L375) | 未关联 |
| P168 | weibo.com /ajax/movie/darwin/list | GET | get；[desktop-index-Xve1TSN5.js:381:11461](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P169 | weibo.com /ajax/movie/hot_base | GET | clickSearchItem；[desktop-index-Xve1TSN5.js:381:36758](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P170 | weibo.com /ajax/movie/hot_search | UNKNOWN | enter；[desktop-index-Xve1TSN5.js:381:36498](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P171 | weibo.com /ajax/movie/hot_suggest | UNKNOWN | suggest；[desktop-index-Xve1TSN5.js:381:35990](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P172 | weibo.com /ajax/movie/hot_top | GET | default；[desktop-index-Xve1TSN5.js:381:37013](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P173 | weibo.com /ajax/multimedia/add_playlist | POST | Alubums → pt；[desktop-index-Xve1TSN5.js:371:58360](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P174 | weibo.com /ajax/multimedia/ai/result | GET | useCommon → Tt → <callback>；[desktop-index-Xve1TSN5.js:371:6907](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P175 | weibo.com /ajax/multimedia/audio/aigc/list | GET | getList；[desktop-glowcut-embed-BDqysr88.js:10:5547](../../work/frontend_trace_2026-10-09/sources/desktop-glowcut-embed-BDqysr88.js#L10) | 未关联 |
| P176 | weibo.com /ajax/multimedia/audio/publish_display_config | UNKNOWN | getChannelList → <callback> → <callback>；[desktop-index-Xve1TSN5.js:347:58870](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L347) | 未关联 |
| P177 | weibo.com /ajax/multimedia/batch | UNKNOWN | requireDist → constructor；[desktop-index-Xve1TSN5.js:364:55420](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L364) | 未关联 |
| P178 | weibo.com /ajax/multimedia/bindAudioRss | POST | setup → u → <callback>；[desktop-AddRss-BdjOmDCK.js:2:12958](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P179 | weibo.com /ajax/multimedia/cancelLikeLiveSummary | UNKNOWN | constructor → <callback>；[desktop-index-Xve1TSN5.js:416:257384](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L416) | 未关联 |
| P180 | weibo.com /ajax/multimedia/changeAutoPub | POST | N → P → <callback>；[desktop-AddRss-BdjOmDCK.js:2:13618](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P181 | weibo.com /ajax/multimedia/checkRssValid | GET | setup → i → <callback>；[desktop-AddRss-BdjOmDCK.js:2:1291](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P182 | weibo.com /ajax/multimedia/create_collection | POST | setup → confirm；[desktop-AudioAlbumAddLayer-BwtguooD.js:1:1148](../../work/frontend_trace_2026-10-09/sources/desktop-AudioAlbumAddLayer-BwtguooD.js#L1) | 未关联 |
| P183 | weibo.com /ajax/multimedia/createCert | POST | updateUrl → <callback> → <callback>；[desktop-index-Xve1TSN5.js:559:15040](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L559) | 未关联 |
| P184 | weibo.com /ajax/multimedia/deleteVideoSubTitle | POST | handleDelete → action；[desktop-UploadSrt-DqkZOhkg.js:1:1690](../../work/frontend_trace_2026-10-09/sources/desktop-UploadSrt-DqkZOhkg.js#L1) | 未关联 |
| P185 | weibo.com /ajax/multimedia/dispatch | UNKNOWN | requireDist → constructor；[desktop-index-Xve1TSN5.js:364:55298](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L364) | 未关联 |
| P186 | weibo.com /ajax/multimedia/fileUpload | POST | setup → _ → <callback>；[desktop-AddRss-BdjOmDCK.js:2:1970](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P187 | weibo.com /ajax/multimedia/get_all | GET | setup → A；[desktop-AudioAlbum-BOoJvsx6.js:2:1074](../../work/frontend_trace_2026-10-09/sources/desktop-AudioAlbum-BOoJvsx6.js#L2) | 未关联 |
| P188 | weibo.com /ajax/multimedia/get${t?"Audio":"Video"}EditInfo | GET | getVideoEditInfo；[desktop-Audio-HJ2XG9oS.js:8:8768](../../work/frontend_trace_2026-10-09/sources/desktop-Audio-HJ2XG9oS.js#L8) | 未关联 |
| P189 | weibo.com /ajax/multimedia/getAIClipInfo | GET | getAIClipInfo；[desktop-Audio-HJ2XG9oS.js:8:12433](../../work/frontend_trace_2026-10-09/sources/desktop-Audio-HJ2XG9oS.js#L8) | 未关联 |
| P190 | weibo.com /ajax/multimedia/getapproval | GET | mounted → <callback>；[desktop-Audio-HJ2XG9oS.js:8:14434](../../work/frontend_trace_2026-10-09/sources/desktop-Audio-HJ2XG9oS.js#L8) | 未关联 |
| P191 | weibo.com /ajax/multimedia/getAudioEditInfo | GET | $t → Ma；[desktop-AudioPublish-D7hVJRd8.js:2:11336](../../work/frontend_trace_2026-10-09/sources/desktop-AudioPublish-D7hVJRd8.js#L2) | 未关联 |
| P192 | weibo.com /ajax/multimedia/getAudioUrl | GET | constructor → <callback> → <callback>；[desktop-index-Xve1TSN5.js:497:7639](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L497) | 未关联 |
| P193 | weibo.com /ajax/multimedia/getCocreateUserList | GET | handleShowViewer；[desktop-index-Xve1TSN5.js:775:193715](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P194 | weibo.com /ajax/multimedia/getCutInfo | GET | getCutInfo；[desktop-Audio-HJ2XG9oS.js:8:13273](../../work/frontend_trace_2026-10-09/sources/desktop-Audio-HJ2XG9oS.js#L8) | 未关联 |
| P195 | weibo.com /ajax/multimedia/getHighlightConfig | GET | setup → $ → <callback>；[desktop-HighlightPreload-DPM4KGxb.js:1:698](../../work/frontend_trace_2026-10-09/sources/desktop-HighlightPreload-DPM4KGxb.js#L1) | 未关联 |
| P196 | weibo.com /ajax/multimedia/getLiveCooperatorsList | GET | setup → ct；[desktop-index-Xve1TSN5.js:775:137978](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P197 | weibo.com /ajax/multimedia/getLiveInfo | GET | useLive → R → <callback>；[desktop-index-Xve1TSN5.js:575:92105](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 未关联 |
| P198 | weibo.com /ajax/multimedia/getLiveInfoDetail | GET | getLiveDetail → <callback>；[desktop-index-Xve1TSN5.js:575:128268](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 未关联 |
| P199 | weibo.com /ajax/multimedia/getRssInfo | GET | setup → o → <callback>；[desktop-index-Xve1TSN5.js:775:127497](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P200 | weibo.com /ajax/multimedia/getRssInfoBrief | GET | setup → c → <callback>；[desktop-AddRss-BdjOmDCK.js:2:1457](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P201 | weibo.com /ajax/multimedia/getSsigUrl | GET | updateUrl → <callback> → <callback>；[desktop-index-Xve1TSN5.js:559:15126](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L559) | 未关联 |
| P202 | weibo.com /ajax/multimedia/getVideoEditInfo | GET | jl → xt；[desktop-VideoPublish-OiF4iOcI.js:8:7385](../../work/frontend_trace_2026-10-09/sources/desktop-VideoPublish-OiF4iOcI.js#L8) | 未关联 |
| P203 | weibo.com /ajax/multimedia/getVideoList | GET | getVideoList；[desktop-videoManage-DquMlqMK.js:1:777](../../work/frontend_trace_2026-10-09/sources/desktop-videoManage-DquMlqMK.js#L1) | 未关联 |
| P204 | weibo.com /ajax/multimedia/getVideoUrl | GET | constructor → <callback> → <callback>；[desktop-index-Xve1TSN5.js:559:20365](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L559) | 未关联 |
| P205 | weibo.com /ajax/multimedia/initVerify | POST | <callback> → <callback> → <callback>；[desktop-index-Xve1TSN5.js:369:28128](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L369) | 未关联 |
| P206 | weibo.com /ajax/multimedia/mediaGroupInit | GET | uploadFiles → <callback>；[desktop-index-Xve1TSN5.js:369:25803](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L369) | 未关联 |
| P207 | weibo.com /ajax/multimedia/output | UNKNOWN, GET | requireDist → constructor；[desktop-index-Xve1TSN5.js:364:55362](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L364) | 未关联 |
| P208 | weibo.com /ajax/multimedia/planet_video_modify | POST | open；[desktop-index-Xve1TSN5.js:387:1122](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L387) | 未关联 |
| P209 | weibo.com /ajax/multimedia/publish_display_config${c?`?${c}`:""} | UNKNOWN | getChannelList；[desktop-index-Xve1TSN5.js:347:58725](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L347) | 未关联 |
| P210 | weibo.com /ajax/multimedia/relatedVideoList | UNKNOWN | fetchRelatedVideo；[desktop-index-Xve1TSN5.js:775:196889](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P211 | weibo.com /ajax/multimedia/rss_publisher_config | GET | setup → Pe；[desktop-Audio-HJ2XG9oS.js:2:5585](../../work/frontend_trace_2026-10-09/sources/desktop-Audio-HJ2XG9oS.js#L2) | 未关联 |
| P212 | weibo.com /ajax/multimedia/rss/bind | POST | setup → $t；[desktop-CoCreation-BO8TQ9jh.js:27:18515](../../work/frontend_trace_2026-10-09/sources/desktop-CoCreation-BO8TQ9jh.js#L27) | 未关联 |
| P213 | weibo.com /ajax/multimedia/rssAuditSubmit | POST | setup → _ → <callback>；[desktop-AddRss-BdjOmDCK.js:2:2024](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P214 | weibo.com /ajax/multimedia/rssPublishHome | GET | setup → _ → <callback>；[desktop-AddRss-BdjOmDCK.js:2:12277](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P215 | weibo.com /ajax/multimedia/setLikeLiveSummary | UNKNOWN | constructor → <callback>；[desktop-index-Xve1TSN5.js:416:257346](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L416) | 未关联 |
| P216 | weibo.com /ajax/multimedia/submitVideoEditInfo | POST | submitEditInfo；[desktop-Audio-HJ2XG9oS.js:8:8283](../../work/frontend_trace_2026-10-09/sources/desktop-Audio-HJ2XG9oS.js#L8) | 未关联 |
| P217 | weibo.com /ajax/multimedia/unbindAudioRss | POST | <callback> → action → <callback>；[desktop-AddRss-BdjOmDCK.js:2:12779](../../work/frontend_trace_2026-10-09/sources/desktop-AddRss-BdjOmDCK.js#L2) | 未关联 |
| P218 | weibo.com /ajax/multimedia/update_collection | POST | setup → confirm；[desktop-AudioAlbumAddLayer-BwtguooD.js:1:849](../../work/frontend_trace_2026-10-09/sources/desktop-AudioAlbumAddLayer-BwtguooD.js#L1) | 未关联 |
| P219 | weibo.com /ajax/multimedia/uploadVideoSubtitle | POST | confirmForm；[desktop-UploadSrt-DqkZOhkg.js:1:3033](../../work/frontend_trace_2026-10-09/sources/desktop-UploadSrt-DqkZOhkg.js#L1) | 未关联 |
| P220 | weibo.com /ajax/multimedia/user_playlists_get | GET | getUserPlayList；[desktop-index-Xve1TSN5.js:347:58568](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L347) | 未关联 |
| P221 | weibo.com /ajax/multimedia/videoDelete | POST | delVideo → action；[desktop-videoManage-DquMlqMK.js:1:1572](../../work/frontend_trace_2026-10-09/sources/desktop-videoManage-DquMlqMK.js#L1) | 未关联 |
| P222 | weibo.com /ajax/profile/albumlist | GET | fetchAlbum；[desktop-index-Xve1TSN5.js:749:71045](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P223 | weibo.com /ajax/profile/createGroup | UNKNOWN | setup → Et；[desktop-index-Xve1TSN5.js:33:20028](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P224 | weibo.com /ajax/profile/deleteRecentlyVisited | POST | useManage → handleDelete → action；[desktop-index-Xve1TSN5.js:706:65596](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 未关联 |
| P225 | weibo.com /ajax/profile/destroyBatch | POST | useBatchOperate → ht → action；[desktop-index-Xve1TSN5.js:706:49586](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 未关联 |
| P226 | weibo.com /ajax/profile/destroyFollowers | POST | setup → Nt → action；[desktop-index-Xve1TSN5.js:344:40465](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P227 | weibo.com /ajax/profile/destroyGroup | POST | useGroupEdit → handleDelGroup；[desktop-index-Xve1TSN5.js:33:18233](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P228 | weibo.com /ajax/profile/destroyPage | POST | useFollowAction → handleClickFoBtn → action；[desktop-index-Xve1TSN5.js:722:30106](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L722) | 未关联 |
| P229 | weibo.com /ajax/profile/detail | GET | fetchDetail；[desktop-index-Xve1TSN5.js:749:117688](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 同路径出现 |
| P230 | weibo.com /ajax/profile/feature | UNKNOWN | apiMap；[desktop-index-Xve1TSN5.js:749:54270](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P231 | weibo.com /ajax/profile/featuredetail | GET | fetchData；[desktop-index-Xve1TSN5.js:749:156202](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P232 | weibo.com /ajax/profile/followContent | GET | setup → Et；[desktop-index-Xve1TSN5.js:749:19766](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 同路径出现 |
| P233 | weibo.com /ajax/profile/getAlbumDetail | GET | fetchAlbumDetail；[desktop-index-Xve1TSN5.js:749:71217](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P234 | weibo.com /ajax/profile/getAudioList | UNKNOWN | getData；[desktop-index-Xve1TSN5.js:749:83348](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P235 | weibo.com /ajax/profile/getCollectionList | GET, UNKNOWN | setup → gt；[desktop-index-Xve1TSN5.js:749:172441](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P236 | weibo.com /ajax/profile/getFeatureContent | UNKNOWN | apiMap；[desktop-index-Xve1TSN5.js:749:54387](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P237 | weibo.com /ajax/profile/getFocusPic | GET | setup → st；[desktop-index-Xve1TSN5.js:749:105141](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P238 | weibo.com /ajax/profile/getFollowerRange | GET | useFilterSelected → <callback>；[desktop-index-Xve1TSN5.js:749:14830](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P239 | weibo.com /ajax/profile/getGroupList | GET | setup → Mt → <callback>；[desktop-index-Xve1TSN5.js:344:39914](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P240 | weibo.com /ajax/profile/getGroupMembers | GET | useFeed → at；[desktop-index-Xve1TSN5.js:706:50096](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 同路径出现 |
| P241 | weibo.com /ajax/profile/getGroups | GET | setup → Ct；[desktop-index-Xve1TSN5.js:33:19872](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 同路径出现 |
| P242 | weibo.com /ajax/profile/getImageWall | GET | getData；[desktop-index-Xve1TSN5.js:749:69314](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P243 | weibo.com /ajax/profile/getLikeList | UNKNOWN | setup → <callback>；[desktop-index-Xve1TSN5.js:767:10406](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P244 | weibo.com /ajax/profile/getMblogTopic | GET | useKeywordSelector → <callback>；[desktop-index-Xve1TSN5.js:670:208321](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P245 | weibo.com /ajax/profile/getMoreCustomUser | GET | dynamicLoad；[desktop-index-Xve1TSN5.js:670:179681](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P246 | weibo.com /ajax/profile/getMuteuser | GET | fetchMuteUser；[desktop-index-Xve1TSN5.js:767:30557](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P247 | weibo.com /ajax/profile/getprofilevideolist | GET | fetchList；[desktop-index-Xve1TSN5.js:767:18671](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P248 | weibo.com /ajax/profile/getRecenltyRecom | GET | useRecomCards → <callback>；[desktop-index-Xve1TSN5.js:706:56759](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 未关联 |
| P249 | weibo.com /ajax/profile/getSpecialAttention | UNKNOWN | fetchData；[desktop-index-Xve1TSN5.js:706:79276](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 未关联 |
| P250 | weibo.com /ajax/profile/getSuperTopicInfo | GET | setup → st；[desktop-index-Xve1TSN5.js:767:16138](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P251 | weibo.com /ajax/profile/getSwitch | GET | useBatchOperate → ft；[desktop-index-Xve1TSN5.js:706:49334](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 同路径出现 |
| P252 | weibo.com /ajax/profile/gettinyvideo | GET, UNKNOWN | fetchList；[desktop-index-Xve1TSN5.js:749:158428](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P253 | weibo.com /ajax/profile/getVideoTab | GET | setup → <callback>；[desktop-index-Xve1TSN5.js:749:177201](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P254 | weibo.com /ajax/profile/getWaterFallContent | UNKNOWN | setup；[desktop-index-Xve1TSN5.js:767:10327](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P255 | weibo.com /ajax/profile/info | GET | useGroups → gt；[desktop-index-Xve1TSN5.js:706:47944](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 同路径出现 |
| P256 | weibo.com /ajax/profile/mbloghistory | GET | useTimeSelector → pt；[desktop-index-Xve1TSN5.js:670:206401](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P257 | weibo.com /ajax/profile/myhot | UNKNOWN, GET | getData；[desktop-index-Xve1TSN5.js:749:96249](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P258 | weibo.com /ajax/profile/searchblog | UNKNOWN | apiMap；[desktop-index-Xve1TSN5.js:749:54354](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P259 | weibo.com /ajax/profile/setAttitudePrivacy | POST | setup → changeStatus；[desktop-index-Xve1TSN5.js:767:7818](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P260 | weibo.com /ajax/profile/setGroup | POST | setup → Et；[desktop-index-Xve1TSN5.js:33:20727](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P261 | weibo.com /ajax/profile/side/hotvideo | GET | mounted；[desktop-index-Xve1TSN5.js:670:184087](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P262 | weibo.com /ajax/profile/sidedetail | GET | fetchData；[desktop-index-Xve1TSN5.js:670:220174](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P263 | weibo.com /ajax/profile/superfollow | POST | useFollowAction → handleClickFoBtn；[desktop-index-Xve1TSN5.js:722:30319](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L722) | 未关联 |
| P264 | weibo.com /ajax/profile/tablist | GET | setup → st；[desktop-index-Xve1TSN5.js:749:27427](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 同路径出现 |
| P265 | weibo.com /ajax/profile/topicContent | GET | setup → R；[desktop-index-Xve1TSN5.js:706:66796](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L706) | 同路径出现 |
| P266 | weibo.com /ajax/profile/updateGroup | UNKNOWN | setup → Et；[desktop-index-Xve1TSN5.js:33:20108](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P267 | weibo.com /ajax/profile/updateGroupOrder | POST | useGroupEdit → handleConfirmOrder；[desktop-index-Xve1TSN5.js:33:18746](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P268 | weibo.com /ajax/profile/videoalbumdetail | UNKNOWN | fetchRelatedVideo；[desktop-index-Xve1TSN5.js:775:196990](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P269 | weibo.com /ajax/qrcode/create | GET | reloadQrcode → getQrcode；[desktop-index-Xve1TSN5.js:670:172](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P270 | weibo.com /ajax/savefeedback | POST | setup → vt；[desktop-index-Xve1TSN5.js:772:44038](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772) | 未关联 |
| P271 | weibo.com /ajax/savefirstin | GET | saveFirstIn；[desktop-index-Xve1TSN5.js:33:26647](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L33) | 未关联 |
| P272 | weibo.com /ajax/search/all | GET | initData；[desktop-index-Xve1TSN5.js:772:128708](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772) | 未关联 |
| P273 | weibo.com /ajax/setting/checkNickNameVaild | GET | useScreenName → d → <callback>；[desktop-index-Xve1TSN5.js:767:75679](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P274 | weibo.com /ajax/setting/deleteCareer | POST | setup → ht → action；[desktop-index-Xve1TSN5.js:767:49653](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P275 | weibo.com /ajax/setting/deleteFilteredAssistant | POST | setup → ut → action；[desktop-index-Xve1TSN5.js:767:159224](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P276 | weibo.com /ajax/setting/deleteFilteredStatus | POST | setup → ht → action；[desktop-index-Xve1TSN5.js:767:177428](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P277 | weibo.com /ajax/setting/deleteFilteredUser | POST | setup → Tt → action；[desktop-index-Xve1TSN5.js:767:171347](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P278 | weibo.com /ajax/setting/deleteFilteredWords | POST | setup → _t → action；[desktop-index-Xve1TSN5.js:767:164829](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P279 | weibo.com /ajax/setting/deleteSchool | POST | setup → gt → action；[desktop-index-Xve1TSN5.js:767:65672](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P280 | weibo.com /ajax/setting/getBasicInfo | GET | setup → _t；[desktop-index-Xve1TSN5.js:767:82930](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P281 | weibo.com /ajax/setting/getFilteredAssistant | GET | setup → at；[desktop-index-Xve1TSN5.js:767:158704](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P282 | weibo.com /ajax/setting/getFilteredStatus | GET | setup → ft；[desktop-index-Xve1TSN5.js:767:176936](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P283 | weibo.com /ajax/setting/getFilteredUsers | GET | setup → yt；[desktop-index-Xve1TSN5.js:767:170444](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P284 | weibo.com /ajax/setting/getFilteredWords | GET | setup → mt；[desktop-index-Xve1TSN5.js:767:164350](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P285 | weibo.com /ajax/setting/getPrivacy | GET | setup → ot；[desktop-index-Xve1TSN5.js:767:156371](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P286 | weibo.com /ajax/setting/getSettings | GET | setup → R；[desktop-index-Xve1TSN5.js:767:136539](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P287 | weibo.com /ajax/setting/getWatermark | GET | setup → ht；[desktop-index-Xve1TSN5.js:767:142207](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P288 | weibo.com /ajax/setting/savePrivacy | POST | setup → c；[desktop-index-Xve1TSN5.js:767:152502](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P289 | weibo.com /ajax/setting/searchSchool | GET | setup → <callback>；[desktop-index-Xve1TSN5.js:767:66160](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P290 | weibo.com /ajax/setting/searchUsers | GET | setup → pt；[desktop-index-Xve1TSN5.js:767:169228](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P291 | weibo.com /ajax/setting/setBatch | POST | setup → d；[desktop-index-Xve1TSN5.js:767:134736](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P292 | weibo.com /ajax/setting/updateBlockWords | POST | setup → gt → action；[desktop-index-Xve1TSN5.js:767:163747](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P293 | weibo.com /ajax/setting/updateCareer | POST | setup → gt；[desktop-index-Xve1TSN5.js:767:49966](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P294 | weibo.com /ajax/setting/updateDomain | POST | useDomain → handleSaveDomain → action；[desktop-index-Xve1TSN5.js:767:77627](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P295 | weibo.com /ajax/setting/updateEdu | POST | setup → _t；[desktop-index-Xve1TSN5.js:767:65969](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P296 | weibo.com /ajax/setting/updateExperience | POST | setup → ft；[desktop-index-Xve1TSN5.js:767:142070](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P297 | weibo.com /ajax/setting/updateNickNameVaild | POST | useScreenName → d → <callback>；[desktop-index-Xve1TSN5.js:767:75915](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P298 | weibo.com /ajax/setting/updateProfileBasic | POST | useScreenName → u；[desktop-index-Xve1TSN5.js:767:75387](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P299 | weibo.com /ajax/setting/updateProfileExtend | POST | useEmotion → handleEmotionSelect；[desktop-index-Xve1TSN5.js:767:80282](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P300 | weibo.com /ajax/setting/updateVideoWatermark | POST | setup → pt；[desktop-index-Xve1TSN5.js:767:142490](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P301 | weibo.com /ajax/setting/updateWatermark | POST | setup → ct；[desktop-index-Xve1TSN5.js:767:141456](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L767) | 未关联 |
| P302 | weibo.com /ajax/shop/check/ | UNKNOWN | toolbarChange → <callback>；[desktop-index-Xve1TSN5.js:387:44644](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L387) | 未关联 |
| P303 | weibo.com /ajax/shop/init | GET | insertShop；[desktop-index-Xve1TSN5.js:388:11235](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P304 | weibo.com /ajax/shop/list | GET | getData；[desktop-index-Xve1TSN5.js:381:19104](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P305 | weibo.com /ajax/side/bandUnified | UNKNOWN | setup → vt → <callback>；[desktop-index-Xve1TSN5.js:670:236084](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P306 | weibo.com /ajax/side/cards | GET | getCardsData；[desktop-index-Xve1TSN5.js:670:262545](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P307 | weibo.com /ajax/side/cards/sideBusiness | GET | getData；[desktop-index-Xve1TSN5.js:670:252816](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P308 | weibo.com /ajax/side/cards/sideInterested | GET | getInterested；[desktop-index-Xve1TSN5.js:670:157829](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P309 | weibo.com /ajax/side/cards/sideUser | GET | getData；[desktop-index-Xve1TSN5.js:670:162705](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P310 | weibo.com /ajax/side/hotSearch | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287196](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P311 | weibo.com /ajax/side/search | GET | getSearchData；[desktop-index-Xve1TSN5.js:772:90292](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L772) | 同路径出现 |
| P312 | weibo.com /ajax/statuses/${c} | POST | handlePublish → <callback>；[desktop-index-Xve1TSN5.js:388:7641](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P313 | weibo.com /ajax/statuses/${n} | POST | onClickLike；[desktop-index-Xve1TSN5.js:572:37222](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P314 | weibo.com /ajax/statuses/${r} | POST | onIconLike；[desktop-index-Xve1TSN5.js:575:190513](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 未关联 |
| P315 | weibo.com /ajax/statuses/${u} | POST | toolbarPublish → <callback>；[desktop-index-Xve1TSN5.js:371:764](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L371) | 未关联 |
| P316 | weibo.com /ajax/statuses/acg | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287447](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P317 | weibo.com /ajax/statuses/buildComments | UNKNOWN, GET | getList；[desktop-index-Xve1TSN5.js:573:34374](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L573) | 同路径出现 |
| P318 | weibo.com /ajax/statuses/cancelLike | POST | destoryLike；[desktop-index-Xve1TSN5.js:662:78690](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P319 | weibo.com /ajax/statuses/cancelVote | POST | cancelVote → action；[desktop-index-Xve1TSN5.js:575:186035](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 未关联 |
| P320 | weibo.com /ajax/statuses/checkAllowCommentWithPic | GET | checkAllowShowPic → <callback>；[desktop-index-Xve1TSN5.js:787:1621](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L787) | 同路径出现 |
| P321 | weibo.com /ajax/statuses/checkCanEdit | GET | edit；[desktop-index-Xve1TSN5.js:662:130745](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P322 | weibo.com /ajax/statuses/checkRemarkLink | GET | setup → Ft → <callback>；[desktop-index-Xve1TSN5.js:388:35604](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P323 | weibo.com /ajax/statuses/checkReward | GET | setup → st；[desktop-index-Xve1TSN5.js:575:66372](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 同路径出现 |
| P324 | weibo.com /ajax/statuses/config | GET | getInitData；[desktop-index-Xve1TSN5.js:344:54992](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P325 | weibo.com /ajax/statuses/deleteFilters | POST | setup → Ft → action；[desktop-index-Xve1TSN5.js:344:40699](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P326 | weibo.com /ajax/statuses/destoryFavorites | POST | destoryFavorites；[desktop-index-Xve1TSN5.js:662:78476](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P327 | weibo.com /ajax/statuses/destroy | POST | delete → action；[desktop-index-Xve1TSN5.js:572:32783](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P328 | weibo.com /ajax/statuses/destroyComment | POST | delete → action；[desktop-index-Xve1TSN5.js:572:33317](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P329 | weibo.com /ajax/statuses/editHistory | GET | getList；[desktop-index-Xve1TSN5.js:662:81690](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P330 | weibo.com /ajax/statuses/entertainment | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287251](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P331 | weibo.com /ajax/statuses/explode | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287529](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P332 | weibo.com /ajax/statuses/extend | GET | getExtend；[desktop-index-Xve1TSN5.js:775:112781](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 同路径出现 |
| P333 | weibo.com /ajax/statuses/filterAssistant | POST | filterAssistant → action；[desktop-index-Xve1TSN5.js:572:34205](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P334 | weibo.com /ajax/statuses/filterMentionsWeibo | POST | filterMentionsWeibo → action；[desktop-index-Xve1TSN5.js:662:128116](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P335 | weibo.com /ajax/statuses/filterUser | POST | setup → kt → action；[desktop-index-Xve1TSN5.js:344:39407](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P336 | weibo.com /ajax/statuses/filterWeibo | POST | filterWeibo → action；[desktop-index-Xve1TSN5.js:662:127650](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P337 | weibo.com /ajax/statuses/generate | POST | generate → <callback>；[desktop-index-Xve1TSN5.js:388:17976](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P338 | weibo.com /ajax/statuses/getPreUpdate | GET | getPreUpdate；[desktop-index-Xve1TSN5.js:388:20730](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P339 | weibo.com /ajax/statuses/getSecondAttentionBridgeUser | GET | setup → vt；[desktop-index-Xve1TSN5.js:575:30942](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 未关联 |
| P340 | weibo.com /ajax/statuses/life | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287295](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P341 | weibo.com /ajax/statuses/likelist | GET, UNKNOWN | setup → gt → <callback>；[desktop-index-Xve1TSN5.js:749:58066](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 同路径出现 |
| P342 | weibo.com /ajax/statuses/likeShow | UNKNOWN | getList；[desktop-index-Xve1TSN5.js:775:93739](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P343 | weibo.com /ajax/statuses/longtext | GET | retweet → <callback>；[desktop-index-Xve1TSN5.js:572:35057](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P344 | weibo.com /ajax/statuses/mentions | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:354113](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 同路径出现 |
| P345 | weibo.com /ajax/statuses/mineBand | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287144](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P346 | weibo.com /ajax/statuses/modifyVisible | POST | getModifyVisibleApi；[desktop-index-Xve1TSN5.js:662:122955](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P347 | weibo.com /ajax/statuses/mymblog | UNKNOWN | getData；[desktop-index-Xve1TSN5.js:749:81017](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 同路径出现 |
| P348 | weibo.com /ajax/statuses/negativesUpdate | POST | negativesUpdate；[desktop-index-Xve1TSN5.js:670:1243](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P349 | weibo.com /ajax/statuses/normal_repost | UNKNOWN | install → <callback> → <callback>；[desktop-index-Xve1TSN5.js:775:325571](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P350 | weibo.com /ajax/statuses/place | GET | setup → mt；[desktop-index-Xve1TSN5.js:381:31531](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L381) | 未关联 |
| P351 | weibo.com /ajax/statuses/remark_type_show | GET | addComment；[desktop-index-Xve1TSN5.js:662:130010](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P352 | weibo.com /ajax/statuses/repost | POST | feedFastRepost；[desktop-index-Xve1TSN5.js:670:40159](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P353 | weibo.com /ajax/statuses/repostTimeline | UNKNOWN | getList；[desktop-index-Xve1TSN5.js:573:34065](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L573) | 同路径出现 |
| P354 | weibo.com /ajax/statuses/schedule/destory | POST | destory → action；[desktop-Schedule-CxbtwBtk.js:1:6032](../../work/frontend_trace_2026-10-09/sources/desktop-Schedule-CxbtwBtk.js#L1) | 未关联 |
| P355 | weibo.com /ajax/statuses/schedule/list | GET | query；[desktop-Schedule-CxbtwBtk.js:1:4765](../../work/frontend_trace_2026-10-09/sources/desktop-Schedule-CxbtwBtk.js#L1) | 未关联 |
| P356 | weibo.com /ajax/statuses/schedule/show | GET | edit → <callback>；[desktop-Schedule-CxbtwBtk.js:1:7094](../../work/frontend_trace_2026-10-09/sources/desktop-Schedule-CxbtwBtk.js#L1) | 未关联 |
| P357 | weibo.com /ajax/statuses/schedule/upload | UNKNOWN | install → <callback> → <callback>；[desktop-index-Xve1TSN5.js:775:325662](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P358 | weibo.com /ajax/statuses/schedule/upload_immediately | POST | send → action；[desktop-Schedule-CxbtwBtk.js:1:5681](../../work/frontend_trace_2026-10-09/sources/desktop-Schedule-CxbtwBtk.js#L1) | 未关联 |
| P359 | weibo.com /ajax/statuses/search | GET | setSearchStatuses；[desktop-index-Xve1TSN5.js:670:151601](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P360 | weibo.com /ajax/statuses/searchProfile | UNKNOWN | getData；[desktop-index-Xve1TSN5.js:749:96290](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P361 | weibo.com /ajax/statuses/setLike | POST, UNKNOWN | setup → ct；[desktop-index-Xve1TSN5.js:749:164671](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L749) | 未关联 |
| P362 | weibo.com /ajax/statuses/setVote | POST | setVote；[desktop-index-Xve1TSN5.js:575:185594](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L575) | 未关联 |
| P363 | weibo.com /ajax/statuses/show | CONFIG_ONLY, GET | data；[desktop-index-Xve1TSN5.js:775:110178](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 同路径出现 |
| P364 | weibo.com /ajax/statuses/social | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287332](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P365 | weibo.com /ajax/statuses/sport | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287412](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P366 | weibo.com /ajax/statuses/technology | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287369](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P367 | weibo.com /ajax/statuses/translate | GET | onTranslate；[desktop-index-Xve1TSN5.js:572:38087](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P368 | weibo.com /ajax/statuses/trendRank | CONFIG_ONLY | ；[desktop-index-Xve1TSN5.js:670:287486](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L670) | 未关联 |
| P369 | weibo.com /ajax/statuses/update | POST, UNKNOWN | setup → Pt；[desktop-index-Xve1TSN5.js:388:35045](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P370 | weibo.com /ajax/statuses/updateLike | UNKNOWN | install → <callback> → <callback>；[desktop-index-Xve1TSN5.js:775:325437](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L775) | 未关联 |
| P371 | weibo.com /ajax/statuses/user/count_limit | GET | useTimerCount → timerCount → <callback>；[desktop-index-Xve1TSN5.js:375:7152](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L375) | 未关联 |
| P372 | weibo.com /ajax/statuses/vplus/checkstatus | GET | checkVPlusStatus → <callback>；[desktop-index-Xve1TSN5.js:662:16116](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L662) | 未关联 |
| P373 | weibo.com /ajax/stopic/cates | GET | setup → ft；[desktop-index-Xve1TSN5.js:388:45387](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P374 | weibo.com /ajax/stopic/curl | UNKNOWN | changeFrom；[desktop-index-Xve1TSN5.js:388:52129](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P375 | weibo.com /ajax/stopic/list | GET | setup → ut；[desktop-index-Xve1TSN5.js:388:45548](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L388) | 未关联 |
| P376 | weibo.com /ajax/user/popcard/get | GET | setup → yt → <callback>；[desktop-index-Xve1TSN5.js:344:38300](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L344) | 未关联 |
| P377 | weibo.com /ajax/video/addVote | POST | formSubmit；[desktop-index-Xve1TSN5.js:572:18899](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L572) | 未关联 |
| P378 | weibo.com /ajax/video/publish_associate_video | UNKNOWN | C → relate → <callback>；[desktop-useOriginalVideoRelation-P9OUk3Jy.js:1:1257](../../work/frontend_trace_2026-10-09/sources/desktop-useOriginalVideoRelation-P9OUk3Jy.js#L1) | 未关联 |
| P379 | weibo.com /ajax/vote/config | UNKNOWN | getConfig；[desktop-index-Xve1TSN5.js:387:20765](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L387) | 未关联 |
| P380 | weibo.com /ajax/wegent/task | UNKNOWN | ；[desktop-index-Xve1TSN5.js:347:67002](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L347) | 未关联 |
| P381 | weibo.com /comments/create | UNKNOWN | publish → <callback>；[desktop-index-Xve1TSN5.js:787:4465](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L787) | 未关联 |
| P382 | weibo.com /comments/reply | UNKNOWN | publish → <callback>；[desktop-index-Xve1TSN5.js:787:4447](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L787) | 未关联 |
| P383 | weibo.com /statuses/normal_repost | UNKNOWN | publish → <callback>；[desktop-index-Xve1TSN5.js:787:4394](../../work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js#L787) | 未关联 |
