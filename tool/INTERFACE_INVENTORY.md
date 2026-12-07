# 接口发现工具

Python 3 标准库即可运行，无需安装依赖。只分析文本，不调用发现的微博接口，不操作账号。

在项目根目录执行：

```sh
python3 tool/interface_inventory.py \
  --source lib \
  --source ../../work/feed_endpoint_probe \
  --output docs/interfaces
```

加入浏览器导出的 HAR：

```sh
python3 tool/interface_inventory.py \
  --source lib \
  --har /你的路径/weibo.har \
  --output docs/interfaces
```

自动下载指定的公开官网脚本并整理（不附带账号凭证）：

```sh
python3 tool/interface_inventory.py \
  --source lib \
  --js-url https://h5.sinaimg.cn/m/weibo-lite/js/composer.b7cc9913.js \
  --output docs/interfaces
```

`--source`、`--har`、`--js-url` 都可以重复传入。每次输出覆盖同目录的 `interfaces.md` 和 `interfaces.json`；要保留旧结果请换输出目录。JS 文件名随官网版本变化，需要更新 URL。网络模式只接受指定官方 CDN 的 HTTPS JS，拒绝重定向，限制体积和超时。

## 输出含义

- 源码路径：找到了字符串，不代表请求成功。相对路径的主机按 `/ajax/` 与移动站路径规则推断，JSON 保留 `host_inferred`。
- HAR 中观察到请求：只证明浏览器发出过请求；记录方法、参数名、HTTP 状态，不记录参数值、Cookie、Authorization、请求正文或响应正文。
- `verified_usable` 始终为 false。HTTP 200 可能是未登录或错误页面，必须另外核对业务结果；本工具不会猜测。
- 功能分类依据路径关键词推断；UNKNOWN 表示源码不足以确定请求方法。
- 数字路径段归一为 `:id`；只纳入 m.weibo.cn 和 weibo.com 的接口路径。静态正则不执行 JS，会遗漏动态拼接的路径；也可能收录已弃用接口。

HAR 原文件可能含私人数据，请保存在项目外；工具不会修改或复制原文件。网络录制、登录和触发网页功能仍由浏览器完成，本工具自动处理已经收集到的记录，不是自动遍历网站的机器人。

测试：`python3 -m unittest discover -s tool/tests -v`
