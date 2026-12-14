# 收藏标签实现与验证

2026-11-28。入口为「我的 → 收藏和我的点赞 → 收藏」。再次点击当前收藏标签打开选择器，可选全部收藏、未加标签及官网已有标签。切入收藏时只切页，选中后再次点开；不增加独立筛选顶栏。系统项和错误已提供中英文，长标签支持省略及窄屏大字号。

## 已接入

- 目录：GET `/ajax/favorites/tags?page=N&is_show_total=1`。顶层读取 tags、total_number、fav_total_num、unclassified_num；行读取 id/tag/count。按累计标签数续页。
- 内容：GET `/ajax/favorites/all_fav?page=N&with_total=true`；全部省略tid，未加标签tid=-1，自定义标签使用正整数ID。列表data.status；按total_page或count与data.total_number判断终页，空页结束。
- 每页验证桌面会话UID，整个身份／内容请求链检查会话代次。游标绑定账号、范围及标签；不能把标签A的第二页用于标签B或点赞。
- 目录、各收藏标签和点赞分别保留状态。列表及目录均用共享自动分页，短页自动补齐，失败暂停并重试，重复目录页停止；切换和迟到响应隔离，换号关闭原选择器并丢弃旧内容。
- 当前标签改名同步入口，当前标签删除后回到全部。各标签滚动位置独立保留；状态栏回顶继续作用于当前范围。
- 每行验证帖子结构，删除占位不冒充可用帖子；连续纯删除页会向后查找，每次最多五页，超限明确失败保留旧内容，防止异常响应造成无界请求。

2026-11-28 交付读取和按标签浏览，页面状态按账号隔离。服务端写入见 [F04](#f04-收藏标签写入)。

## 官网证据及限制

保存的官网 bundle：`work/frontend_trace_2026-10-09/sources/desktop-index-Xve1TSN5.js`，`useCollectFav` 字符约285398，当前收藏页读取函数约5297436；官方把 id0 和 id-1 作为全部／未分类系统项，按累计目录行数与total_number继续取标签。

旧官网JSON采样（`docs/interfaces/weibo-desktop-page-capture-final-2026-10-08.json`）记录标签GET成功，顶层为tags空数组及三项统计，收藏列表有data.status和顶层count/total_page。

本轮 Codex 内置浏览器使用现有登录，从个人主页进入 `/u/favorites?page=1`，实际显示全部11、未添加标签11；点击未添加标签后URL为 `page=1&tid=-1`。未创建或改动真实标签，未清理登录。直接导航JSON地址返回Forbidden，因此没有将页面只读验证宣称为接口完整实测。当前账号没有自定义标签，非空目录、多页目录及真实标签内容仍待实际账号验证。

## 回归与审查

专项31项通过（2秒）：接口形状、累计目录分页、特殊标签、过滤内容终页、跨账号／范围游标、会话变化、损坏数据、删除占位跨页和请求上限、目录刷新和迟到结果、失败重试、中英文、自动补页、独立滚动、换号面板清理、窄屏大字号、键盘／整块触控入口、改名／删除和API替换。

独立只读审查发现五项：删除占位页截断、改名未同步、键盘／触控区域遗漏、部分损坏行静默丢弃、API替换保留旧守卫。五项均先复现RED再修复，专项最终通过。主入口保留稳定API实例，正常父页面重建不清空范围；明确替换API会重建私有状态。没有把静态审查记为真实账号接口验收。

全量Flutter测试 **933项通过**（47秒），静态检查无问题（4.4秒）。Android Debug APK构建通过（Gradle12.5秒），iOS Simulator Debug构建通过（Xcode16.6秒），SDK为项目Flutter3.50.0。产物为 `build/app/outputs/flutter-apk/app-debug.apk`、`build/ios/iphonesimulator/Runner.app`；本轮未覆盖安装或改动现有登录数据。

日志位于 `/private/tmp/weibo-tags-focused.log`、`weibo-tags-full-tests.log`、`weibo-tags-analyze.log`、`weibo-tags-android-build.log`、`weibo-tags-ios-build.log`（后四项同目录）。保留原生依赖版本及已安装App数据。

完成核对：所选读取／选择／续页功能均已实现，专项和全量回归、分析和双端编译通过；独立审查的五项问题均有RED→GREEN记录。真实非空标签样本限制已记入待办“已有代码，仍待验证”，不以测试替身或构建代替账号实测。

## F04 收藏标签写入

| 操作 | 桌面官网契约 | 客户端行为 |
| --- | --- | --- |
| 新建与编辑贴标 | POST `/ajax/favorites/tags/update`，`id` 为微博 ID，`tags` 为英文逗号分隔的完整名称列表。清空时官网请求拦截器省略空的 `tags` 字段。成功读取 `data.tags`。 | 「管理标签 → 新建标签」先选择一条收藏，再填写新名称。收藏卡片的「编辑标签」可勾选现有标签或输入新名称，每条最多两个。已贴标签从收藏列表对应条目的 `status[].tags` 初始化。 |
| 改名 | POST `/ajax/favorites/tags/update_batch`，传标签 `id` 和新名称 `tag`。成功读取 `data.id`。 | 按官网允许的字符和长度验证，检查目录中的重名。当前筛选跟随返回的标签 ID。 |
| 删除 | POST `/ajax/favorites/tags/destroy_batch`，传标签 `id`。 | 确认时说明所有相关微博会移除该标签且保留收藏。成功删除当前标签后切回全部收藏。 |
| 会话与失败 | 三条路径都使用桌面会话和表单编码，由现有传输设置 Referer、Origin 和 XSRF 标头。 | 验证桌面 UID，在提交前及响应后核对会话代次。明确拒绝时保留编辑内容与现有列表，结果未确认时读回目录和当前收藏，停在提示处。目录和新建流程中的收藏选取列表复用自动分页。 |
| 证据 | 官网 bundle `index-Xve1TSN5.js` 的 SHA-256 为 `af4124f76c1b34358122baa8b0a517bb2e1c6691a17cd6ff5ca93f237466073b`，与历史记录一致。字符偏移约 286311（贴标及删除）、289350（保存选择）、5286250（改名）、6222180（表单默认值及空字段处理）。 | 本轮依据官网静态脚本与合成请求／响应验证。Codex 内置浏览器连接不可用，真实账号写入与官网回读待验收。[官网脚本](https://h5.sinaimg.cn/m/weibo-pro-next/assets/index-Xve1TSN5.js) · [历史路径 P104–P107](interfaces/frontend-paths-2026-10-09.md) · [写入回归](../test/favorite_tags_write_test.dart) |
| 2026-12-05 验证 | 收藏、账号收藏库及相关专项 77 项通过、0 失败。静态分析 0 问题，ARB 1,163 键、0 未引用。Android Debug APK 已构建。 | 扩展检查中的点赞长按尺寸断言在改动前归档副本同样复现（34 dp，预期至少 48 dp）。[F04 验收台账](weibo-feature-roadmap.md#f04) |
