# 接口发现与台账工具（v2）

Python 3 标准库即可运行，无需安装依赖。工具只做源码静态提取与日志归集，**不调用任何微博接口，不读写真实账号凭证**。

## 常用生成命令

在工程根目录执行，从 `lib/` 源码、传输层白名单（`WeiboTransport` / `WebImTransport`）与脱敏真机探针日志生成 [docs/interfaces/interfaces.md](../docs/interfaces/interfaces.md)：

```sh
python3 tool/interface_inventory.py \
  --source lib \
  --probe-log docs/testing/runs/evidence/2026-12-10-live-health-probe.jsonl \
  --probe-date 2026-12-10 \
  --output docs/interfaces
```

可选输入参数（均可重复传入）：
- `--source <path>`：扫描 `.dart` / `.js` / `.kt` 源码（自动跳过 Dart `import`/`export`/`part` 行、资源后缀、插值模板及不完整前缀；从 `Uri.https('host', '/path', {...})` 提取精确域名、参数键和读写方法）。
- `--probe-log <path>`：关联真机探针 `integration_test/all_endpoints_health_probe_test.dart` 输出的脱敏 `HEALTH_PROBE` / `HEALTH_SUMMARY` 日志，按域名/路径聚合最新实测状态。
- `--probe-date YYYY-MM-DD`：标注本次真机实测日期。
- `--har <path>`：读取浏览器导出的 HAR 抓包（自动丢弃 Cookie、请求体和响应体，仅保留参数名与状态码；HAR 原始文件可能含隐私，勿提交至仓库）。
- `--js-url <url>`：下载公开 `https://h5.sinaimg.cn/*.js` 官网脚本并提取路径（不携带认证、拒绝重定向、上限 8 MB）。

## 输出与校验约定

- **支持四域**：`m.weibo.cn`、`weibo.com`、`s.weibo.com`、`api.weibo.com`。
- **真机实测语义**：仅凭源码、HAR 或 JS 提取时，`verified_usable` 始终保持 `false`；仅当关联的 `--probe-log` 中观察到真实 `pass` 或 `empty` 时，才将对应接口标记为已实测可用，并保留单条实测耗时、返回条数或 `fail` 错误码。
- **漂移检查**：报告头部自动核对「业务调用但不在传输层白名单」与「仅见于白名单未在业务直接调用」的条目，便于及时发现遗漏的白名单放行或冗余路径。
- **JSON 导出隔离**：生成的 `interfaces.json` 已由 `.gitignore` 忽略，默认只提交脱敏可读的 Markdown 台账 `interfaces.md`。

运行工具单元测试：

```sh
python3 -m unittest discover -s tool/tests -v
```
