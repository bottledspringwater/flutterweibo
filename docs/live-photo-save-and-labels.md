# Live Photo、GIF 与保存（2026-11-25）

## 本次问题与修复

此前把任意 `video`／`videoSrc` 都存入 `liveVideoUrl` 并据此显示 Live Photo；但微博也用这些字段播放转换后的 GIF。保存按钮只下载静图，没有配对保存视频。

现在图片保留服务端 `type`。只有明确的 `livephoto` 类型、有可用视频地址且不是 GIF 图片时，才显示 Live Photo 标识并走配对保存。`gif`、`gifvideos`、`dynamic` 及 GIF 图片地址不被提升为 Live Photo。一般动图原有的静图／视频播放路径仍保留。

快照新增 `images[].mediaType`。旧快照中单独的 `liveVideo` 不能证明类型，不再据此显示 Live Photo；联网刷新后按真实字段重新识别。不删除原有离线内容。

## 提示次数

「长按播放」按设备累计打开 Live Photo 查看器的次数最多显示三次，每次进入最多记一次；缩略图标识不计次。三次后只保留 Live Photo 标识。次数持久化在 UI 设置存储，与登录账号独立。普通图片、GIF、未显示的邻页，以及在存储期间退出的查看器不消耗次数。存储异常时不阻止看图，本次进程内仍有三次上限。

## 保存链路

Dart 先下载完整图片和配对视频，再通过 `weibo/media_save.saveLivePhoto` 传入本地 `imagePath`、`videoPath`。成功返回后才显示已保存；下载或配对失败不退化为只存静图的成功。临时文件在原生操作完成后清理。GIF 走普通图片保存，保持 GIF MIME 和扩展名。

- iOS：生成共享标识的 JPEG／MOV，写入 MakerApple 资产标识、QuickTime content identifier 与 timed still-image marker。先用 `PHLivePhoto` 验证配对资源，再通过一次 Photos 事务添加 photo 和 pairedVideo。
- Android：将兼容 AVC／HEVC 视频及可选 AAC 音轨复封装为 MP4，写入 JPEG XMP Container 目录并附加 MP4，保存为 `MP.jpg` 动态照片。MediaStore 发布失败时删除未完成条目。
- Android 当前要求 JPEG 静图；不支持 HEIC／AVIF、多图／Ultra HDR JPEG 或不兼容的视频编码时明确失败。保存文件含图片和视频，具体相册是否播放动态照片取决于查看器。
- 权限不足、下载失败、格式不支持分开显示简短提示；平台错误与签名 URL 不直接显示给用户。

格式依据：[Android Motion Photo specification](https://developer.android.com/media/platform/motion-photo-format)。

## 网页类型证据

保存的官网脚本位于 `work/frontend_trace_2026-10-09/sources`，偏移为零起始 UTF-8 字节：

- desktop-index-Xve1TSN5.js：3820679，`isLivePhoto` 检查 `type === livephoto`；邻近的 `isGif` 独立检查 gif／dynamic／GIF 图片后缀。
- 同一脚本：4053979，`pid2imgs` 同时从 pic_infos 保留 type 和 video；6744224 表明 GIF 也会获得视频地址。
- mobile-main.b53719c4.js：97276，Live 标识同时要求 livephoto 类型及 videoSrc。

本轮未调用官方 App 专属接口。

## 验证边界

已新增 Flutter 回归：GIF 不误标、移动／桌面类型回填、旧缓存兼容、查看器三次提示、中英文显示、并发计数及关闭回退、配对资源原子提交、视频下载失败不保存静图、GIF 保存格式和原生失败清理。

最终验证：全量 **519 项测试通过**，静态检查无问题，Android Debug APK 与 iOS 模拟器完整构建通过。

原生格式验证：Android Kotlin 编译通过；iOS 模拟器 SDK Swift 类型检查通过；真实生成的 JPEG／MOV 对被 Apple PHLivePhoto 解码器接受；Android 写出的 JPEG／MP4 容器被 AndroidX Media3 解析且视频偏移／长度正确。未在真实手机相册中执行保存或播放验收。

## 文案

精简约 40 条中英文常见提示，覆盖加载、消息、登录、搜索、资料、播放及设置说明。文案只给结果和必要下一步，不向用户解释接口／解析／游标等实现细节。删除、退出、隐私范围和发送结果未确认的关键提醒保持明确，原有本地化键与 legacy 映射不变。


## 系统配对分享（2026-12-02）

图片查看器把已明确识别为 Live Photo 的图片与伴随视频一起交给分享流程。普通图片、GIF 与不含明确实况类型的旧快照继续按自身格式分享。

分享会先下载完整的两项资源，并沿用私有附件认证与流媒体完整导出。`prepareLivePhoto` 复用原生保存的配对编码器，但不写入相册：iOS 准备并验证 JPEG／MOV，保留一个解码后的 `PHLivePhoto`；Android 生成附带 MP4 的 `MP.jpg`。Dart 再次检查账号代际、页面与取消状态后才打开系统分享。

- iOS：将经过 `PHLivePhoto` 验证、保留同一资产标识的 JPEG／MOV 两项资源一起交给 `UIActivityViewController`。这是实况配对资源导出，不承诺接收应用会自动导入为一张实况；接收方必须保留并重建配对。不直接分享 `PHLivePhoto` 显示对象，因为它不具备公开的 `NSItemProviderWriting` 契约，系统可能退化成 `UIImage`。不请求相册写入权限。iPad 使用来源矩形锚定菜单。
- Android：通过系统文件分享交付一个完整动态照片 JPEG，伴随视频位于同一文件中。接收应用对动态照片的播放支持取决于该应用。
- 准备、下载或配对失败时显示分享失败，不把静图降级分享报告为实况成功。取消或切换账号后不会打开分享菜单。文件租约一直保留到系统分享结束，再清理配对对象与临时文件；取消分享不显示错误。

Flutter 定向回归覆盖配对文件租约、原生配对失败、视频下载失败、准备期间取消、私有账号代际变化、不完整原生结果、Android 单文件交付以及查看器实况/GIF 分流。真实设备接收应用的保真播放仍需设备验收。

发布协议边界：归档 `work/live-photo-publish-audit-2026-12-02/` 的三份独立审计均未建立网页实况上传／发布的配对契约。缺少已证实的伴随视频上传、配对响应及发布绑定字段，不能把普通图视频混发作为实况发布。当前改动没有臆造发布字段，也没有执行真实微博发布或媒体发送。


官方 SDK 提供另一条已证实的 iOS 发布路线：[微博官方 iOS SDK](https://github.com/sinaweibosdk/weibo_ios_sdk) 的更新记录说明 SDK 3.3.2 起支持 Live Photo 分享至微博 App 11.7.2 及以上。启用需要在微博开放平台注册本应用，配置属于本应用的 AppKey、Bundle ID 与 Universal Link。用户目前没有已注册应用，因此没有添加不可用的发布入口、SDK 依赖或示例应用凭据；随后用户明确决定无法发布则放弃；这条发布路线不再跟进，配对分享保留。网页上传契约缺失的结论不等于官方 SDK 不支持实况。

本轮新增验证：全量 Flutter **1,169 项通过**，全项目静态检查无问题。独立 Android／iOS 模拟器合成配对测试各 **1 项通过**；iOS 由 Photos 解码器接受配对，Android 验证动态照片文件含 XMP 与 MP4。测试不写相册、不对外发送；接收应用保真验收仍保留。发布已按用户决定取消。

本轮正常 Android Debug APK 与 iOS Simulator Debug 构建均通过；未覆盖安装原有客户端。
