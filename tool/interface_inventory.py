#!/usr/bin/env python3
"""Passive Weibo endpoint inventory (v2).

Extracts endpoint literals, Dart Uri.https calls, transport allowlists, HAR entries,
and sanitized live health probe logs across m.weibo.cn, weibo.com, s.weibo.com,
and api.weibo.com. Never executes network requests against Weibo APIs.
"""
import argparse
import json
import re
import urllib.request
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit

HOSTS = {'m.weibo.cn', 'weibo.com', 's.weibo.com', 'api.weibo.com'}
ROOTS = (
    'api/',
    'ajax/',
    'ajax_proxy/',
    'message/',
    'statuses/',
    'feed/',
    'comments/',
    'profile/',
    'l/',
    'webim/',
)
SEARCH_PATHS = {'/weibo', '/realtime', '/video', '/pic', '/topic'}
IGNORED_EXTENSIONS = (
    '.dart',
    '.kt',
    '.swift',
    '.md',
    '.arb',
    '.yaml',
    '.yml',
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.ttf',
    '.txt',
)
LITERAL = re.compile(
    r'''["']((?:https://(?:m\.weibo\.cn|weibo\.com|s\.weibo\.com|api\.weibo\.com)/|/?)(?:api|ajax_proxy|ajax|message|statuses|feed|comments|profile|l|webim)/[A-Za-z0-9_./!?=&%:-]*)["']'''
)
URI_HTTPS = re.compile(
    r'''Uri\.https\(\s*(['"])(m\.weibo\.cn|weibo\.com|s\.weibo\.com|api\.weibo\.com)\1\s*,\s*(['"])(/[^'"]+)\3(?:\s*,\s*(\{[^{}]*(?:\{[^{}]*\}[^{}]*)*\}))?''',
    re.S,
)
STRING_LITERAL = re.compile(r'''['"](/[A-Za-z0-9_./!:-]+)['"]''')
MAP_KEY_LITERAL = re.compile(r'''['"]([A-Za-z_][A-Za-z0-9_.-]{0,63})['"]\s*:''')
DART_DIRECTIVE = re.compile(r'^\s*(?:import|export|part)\s+[\'"]')
IDENTIFIER = re.compile(r'^[A-Za-z_][A-Za-z0-9_\[\].-]{0,63}$')

MODULE_ORDER = [
    '会话与身份',
    '首页与关注流',
    '微博正文与互动',
    '个人主页与关系',
    '搜索与热搜',
    '超话社区',
    '消息通知',
    '私信与 WebIM 群聊',
    '直播与媒体',
    '官方设置与过滤',
    '待分类',
]

PROBE_SOURCE_HOST = {
    'mobile': 'm.weibo.cn',
    'desktop': 'weibo.com',
    'search': 's.weibo.com',
    'webim': 'api.weibo.com',
    'dual': 'm.weibo.cn',
}


def endpoint(url, host=None):
    parts = urlsplit(url)
    explicit_host = parts.hostname
    host = explicit_host or host
    raw_path = parts.path
    if not raw_path:
        return None
    normalized_path = '/' + raw_path.lstrip('/')
    # Reject directory prefixes, static assets, and Dart/native source paths.
    lower = normalized_path.lower()
    if normalized_path != '/' and normalized_path.endswith('/'):
        return None
    if any(ch in normalized_path for ch in ('$', '{', '}', ' ', '\t', '\n')):
        return None
    if lower.endswith(IGNORED_EXTENSIONS):
        return None
    stripped = normalized_path.lstrip('/')
    if normalized_path in SEARCH_PATHS:
        if host != 's.weibo.com':
            return None
    elif not stripped.startswith(ROOTS):
        return None

    if host is None:
        if stripped.startswith(('ajax/', 'ajax_proxy/', 'l/')):
            host = 'weibo.com'
        elif stripped.startswith('webim/'):
            host = 'api.weibo.com'
        else:
            host = 'm.weibo.cn'
    if host not in HOSTS:
        return None
    # Reject non-API deep-link/page-url matchers when no query/host indicates an API call.
    if normalized_path in {'/message/chat', '/l/wblive'} and explicit_host is None:
        return None
    # Do not retain concrete numeric IDs (3+ digits), while keeping version segments like /2/.
    clean = '/' + re.sub(r'(?<=/)\d{3,}(?=/|$)', ':id', stripped)
    return host, clean


def category(host, path):
    if host == 's.weibo.com' or path in SEARCH_PATHS:
        return '搜索与热搜'
    if host == 'api.weibo.com' or path.startswith('/webim/'):
        return '私信与 WebIM 群聊'
    if path.startswith('/l/'):
        return '直播与媒体'
    if path.startswith(('/ajax_proxy/chaohua/', '/ajax/stopic/', '/ajax/profile/topicContent')):
        return '超话社区'
    for words, label in [
        (('/api/config', '/ajax/statuses/config', '/ajax/config/get_config', 'login'), '会话与身份'),
        (('/message/', '/ajax/message/', '/api/remind/', '/api/chat/', '/api/groupchat/', '/ajax/statuses/mentions', '/ajax/comments/mentions'), '消息通知'),
        (('/side/', '/search', '/suggest/', '/entertainment', '/social', '/technology', '/life', '/sport', '/acg'), '搜索与热搜'),
        (('/feed/', '/container/'), '首页与关注流'),
        (('/profile/', '/friendships/', '/users/'), '个人主页与关系'),
        (('/setting/', '/filter', '/block', '/throwbatch', '/menuback', '/negativesUpdate'), '官方设置与过滤'),
        (('comments/', 'attitudes/', 'repost', 'favorites/', 'likes/', 'statuses/', 'delMyblog'), '微博正文与互动'),
    ]:
        if any(word in path for word in words):
            return label
    return '待分类'


def names(values):
    return sorted({v for v in values if isinstance(v, str) and IDENTIFIER.fullmatch(v)})


def _strip_dart_directives(text):
    return '\n'.join(
        '' if DART_DIRECTIVE.match(line) else line
        for line in text.splitlines()
    )


def _infer_method_from_context(before):
    if re.search(
        r'\.(post|put|delete|patch|postForm|postJson)\s*\(\s*$|'
        r'\b(?:_post|postForm|postJson|uploadPostPhoto|uploadChatPhoto)\s*\([^;]{0,120}$',
        before,
        re.I | re.S,
    ):
        return 'POST'
    if re.search(
        r'\.(get)\s*\(\s*$|'
        r'\b(?:getJson|getDesktopJson|getSearchHtml|getArticleHtml)\s*\([^;]{0,120}$',
        before,
        re.I | re.S,
    ):
        return 'GET'
    return 'UNKNOWN'


class Inventory:
    def __init__(self):
        self.rows = {}
        self.allowlist = {}  # (host, path) -> set of methods ('GET', 'POST')
        self.mobile_api_prefix_allowed = False
        self.live_probes = []
        self.probe_summary = None
        self.probe_date = None

    def add(
        self,
        key,
        method,
        evidence,
        query=(),
        body=(),
        status=None,
        *,
        called=False,
        allowlisted=None,
    ):
        if key is None:
            return
        host, path = key
        row = self.rows.setdefault(
            key,
            dict(
                host=host,
                path=path,
                category=category(host, path),
                methods=set(),
                query_parameters=set(),
                body_fields=set(),
                http_statuses=set(),
                evidence=[],
                live_probes=[],
                allowlisted=False,
                called_in_source=False,
                verified_usable=False,
            ),
        )
        row['methods'].add(method)
        row['query_parameters'].update(names(query))
        row['body_fields'].update(names(body))
        if called:
            row['called_in_source'] = True
        if allowlisted is True:
            row['allowlisted'] = True
        if isinstance(status, int):
            row['http_statuses'].add(status)
        if evidence and evidence not in row['evidence']:
            row['evidence'].append(evidence)

    def _record_allowlist(self, host, path, method, label):
        key = endpoint(f'https://{host}{path}', host=host)
        if key is None:
            return
        self.allowlist.setdefault(key, set()).add(method)
        self.add(
            key,
            method,
            {'kind': 'transport_allowlist', 'source': label, 'host_inferred': False},
            allowlisted=True,
        )

    def parse_transport_allowlists(self, text, label):
        if label == 'weibo_transport.dart':
            if "uri.path.startsWith('/api/')" in text:
                self.mobile_api_prefix_allowed = True
            m_mobile = re.search(
                r'site\s*==\s*WeiboSite\.mobile\s*\?\s*\((.*?)\)\s*:\s*const\s*\{(.*?)\}\.contains\(uri\.path\)',
                text,
                re.S,
            )
            if m_mobile:
                for p in STRING_LITERAL.findall(m_mobile.group(1)):
                    self._record_allowlist('m.weibo.cn', p, 'GET', label)
                for p in STRING_LITERAL.findall(m_mobile.group(2)):
                    self._record_allowlist('weibo.com', p, 'GET', label)
            m_fav = re.search(
                r'const\s+_favoriteTagFormPaths\s*=\s*\{(.*?)\};', text, re.S
            )
            fav_paths = STRING_LITERAL.findall(m_fav.group(1)) if m_fav else []
            for p in fav_paths:
                self._record_allowlist('weibo.com', p, 'POST', label)
            m_search = re.search(
                r'Future<String>\s+getSearchHtml\(Uri\s+uri\).*?!const\s*\{(.*?)\}\s*\.contains\(uri\.path\)',
                text,
                re.S,
            )
            if m_search:
                for p in STRING_LITERAL.findall(m_search.group(1)):
                    self._record_allowlist('s.weibo.com', p, 'GET', label)
            m_post = re.search(
                r':\s*desktop\s*\?\s*uri\.scheme\s*==.*?const\s*\{(.*?)\}\.contains\(uri\.path\)\s*:\s*\(isWeiboApiUri.*?const\s*\{(.*?)\}\.contains\(uri\.path\)',
                text,
                re.S,
            )
            if m_post:
                for p in STRING_LITERAL.findall(m_post.group(1)):
                    self._record_allowlist('weibo.com', p, 'POST', label)
                for p in STRING_LITERAL.findall(m_post.group(2)):
                    self._record_allowlist('m.weibo.cn', p, 'POST', label)
            self._record_allowlist('m.weibo.cn', '/api/statuses/uploadPic', 'POST', label)
            self._record_allowlist('m.weibo.cn', '/api/chat/upload', 'POST', label)
            self._record_allowlist('m.weibo.cn', '/api/container/getIndex', 'GET', label)
            self._record_allowlist('weibo.com', '/ajax/statuses/editHistory', 'GET', label)
        elif label == 'webim_transport.dart':
            for var, method in [('_identityPath', 'GET'), ('_readPaths', 'GET'), ('_writePaths', 'POST')]:
                m = re.search(rf'static\s+const\s+{var}\s*=\s*(.*?);', text, re.S)
                if m:
                    for p in STRING_LITERAL.findall(m.group(1)):
                        self._record_allowlist('api.weibo.com', p, method, label)
            for p in ('/webim/fileplatform/init.json', '/webim/uploadx.json'):
                self._record_allowlist('api.weibo.com', p, 'POST', label)

    def source(self, text, label):
        is_dart = label.endswith('.dart')
        if is_dart and label in {'weibo_transport.dart', 'webim_transport.dart'}:
            self.parse_transport_allowlists(text, label)
        scan_text = _strip_dart_directives(text) if is_dart else text
        transport_def_file = label in {'weibo_transport.dart', 'webim_transport.dart'}

        # 1. Exact Uri.https('host', '/path', { ... }) extraction for Dart.
        uri_spans = []
        if is_dart:
            for match in URI_HTTPS.finditer(scan_text):
                host, raw_path, query_block = match.group(2), match.group(4), match.group(5)
                key = endpoint(f'https://{host}{raw_path}', host=host)
                if key is None:
                    continue
                uri_spans.append((match.start(), match.end()))
                before = scan_text[max(0, match.start() - 140) : match.start()]
                method = _infer_method_from_context(before)
                query_keys = MAP_KEY_LITERAL.findall(query_block) if query_block else []
                self.add(
                    key,
                    method,
                    {
                        'kind': 'source_uri',
                        'source': label,
                        'line': scan_text.count('\n', 0, match.start()) + 1,
                        'host_inferred': False,
                    },
                    query=query_keys,
                    called=not transport_def_file or method == 'POST',
                )

        # 2. General literal scan (for JS, dynamic string routes in Dart, and unit tests).
        for match in LITERAL.finditer(scan_text):
            if any(s <= match.start() < e for s, e in uri_spans):
                continue
            url = match.group(1)
            key = endpoint(url)
            if key is None:
                continue
            before = scan_text[max(0, match.start() - 140) : match.start()]
            method = _infer_method_from_context(before)
            self.add(
                key,
                method,
                {
                    'kind': 'source_literal',
                    'source': label,
                    'line': scan_text.count('\n', 0, match.start()) + 1,
                    'host_inferred': not url.startswith('https://'),
                },
                query=[k for k, _ in parse_qsl(urlsplit(url).query)],
                called=not transport_def_file,
            )

    def har(self, document, label):
        entries = document.get('log', {}).get('entries', [])
        if not isinstance(entries, list):
            raise ValueError('HAR log.entries must be an array')
        for entry in entries:
            request = entry.get('request', {})
            url = request.get('url', '')
            # HAR must carry an explicit host; never infer it from untrusted URLs.
            if urlsplit(url).hostname not in HOSTS:
                continue
            key = endpoint(url)
            method = request.get('method', 'UNKNOWN').upper()
            if method not in {'GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'}:
                method = 'UNKNOWN'
            query = [p.get('name') for p in request.get('queryString', [])]
            query += [k for k, _ in parse_qsl(urlsplit(url).query)]
            post = request.get('postData', {})
            body = [p.get('name') for p in post.get('params', [])]
            mime = post.get('mimeType', '').split(';')[0].strip()
            if mime == 'application/x-www-form-urlencoded':
                body += [k for k, _ in parse_qsl(post.get('text', ''))]
            elif mime == 'application/json':
                try:
                    value = json.loads(post.get('text', ''))
                    if isinstance(value, dict):
                        body += list(value)
                except (ValueError, TypeError):
                    pass
            self.add(
                key,
                method,
                {'kind': 'network_observed', 'source': label},
                query,
                body,
                entry.get('response', {}).get('status'),
            )

    def probe_log(self, text, label, probe_date=None):
        if probe_date:
            self.probe_date = probe_date
        for line in text.splitlines():
            s = line.strip()
            if s.startswith('HEALTH_SUMMARY '):
                try:
                    self.probe_summary = json.loads(s[len('HEALTH_SUMMARY '):])
                except ValueError:
                    pass
                continue
            if s.startswith('HEALTH_PROBE '):
                s = s[len('HEALTH_PROBE '):]
            elif not (s.startswith('{') and '"status"' in s and '"path"' in s):
                continue
            try:
                entry = json.loads(s)
            except ValueError:
                continue
            if not isinstance(entry, dict):
                continue
            src = entry.get('source')
            path = entry.get('path')
            host = PROBE_SOURCE_HOST.get(src)
            if not host or not isinstance(path, str):
                continue
            key = endpoint(f'https://{host}{path}', host=host)
            if key is None:
                continue
            status = entry.get('status')
            http = entry.get('http')
            self.add(
                key,
                'GET',
                {
                    'kind': 'live_probe',
                    'source': label,
                    'probe_name': entry.get('name'),
                    'probe_source': src,
                    'status': status,
                },
                status=http if isinstance(http, int) else None,
            )
            row = self.rows[key]
            probe_fact = {
                k: entry[k]
                for k in (
                    'name',
                    'group',
                    'source',
                    'status',
                    'http',
                    'weiboCode',
                    'count',
                    'ms',
                    'errorKind',
                    'diagnosticTag',
                    'reason',
                )
                if k in entry and entry[k] is not None
            }
            if probe_date:
                probe_fact['date'] = probe_date
            row['live_probes'].append(probe_fact)
            self.live_probes.append((key, probe_fact))
            if status in {'pass', 'empty'}:
                row['verified_usable'] = True

    def export(self):
        result = []
        for key, row in sorted(self.rows.items()):
            allow_methods = set(self.allowlist.get(key, set()))
            if (
                self.mobile_api_prefix_allowed
                and key[0] == 'm.weibo.cn'
                and key[1].startswith('/api/')
                and 'POST' not in row['methods']
            ):
                allow_methods.add('GET')
            output = {
                k: sorted(v) if isinstance(v, set) else v
                for k, v in row.items()
            }
            if allow_methods:
                output['allowlisted'] = True
                output['methods'] = sorted(
                    (set(output['methods']) | allow_methods) - {'UNKNOWN'}
                ) or ['UNKNOWN']
            elif len(output['methods']) > 1 and 'UNKNOWN' in output['methods']:
                output['methods'].remove('UNKNOWN')
            output['sources'] = sorted(
                {
                    e['source']
                    for e in output['evidence']
                    if e.get('kind') in {'source_uri', 'source_literal', 'network_observed'}
                }
            )
            result.append(output)
        return result


def fetch_script(url):
    parts = urlsplit(url)
    if (
        parts.scheme != 'https'
        or parts.hostname != 'h5.sinaimg.cn'
        or not parts.path.endswith('.js')
        or parts.query
        or parts.username
    ):
        raise ValueError('Only explicit HTTPS .js URLs on h5.sinaimg.cn are allowed')

    # No authentication or cookies; reject redirects to keep retrieval bounded.
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl):
            return None

    opener = urllib.request.build_opener(NoRedirect)
    with opener.open(url, timeout=20) as response:
        data = response.read(8_000_001)
    if len(data) > 8_000_000:
        raise ValueError('Script exceeds 8 MB')
    return data.decode('utf-8')


def _format_live_probe(row):
    probes = row.get('live_probes') or []
    if probes:
        parts = []
        for p in probes:
            status = p.get('status', 'unknown')
            name = p.get('name', '')
            if status == 'pass':
                detail = f'http={p.get("http", 200)}'
                if 'count' in p:
                    detail += f', n={p["count"]}'
                if 'ms' in p:
                    detail += f', {p["ms"]}ms'
                parts.append(f'`pass` ({name}: {detail})')
            elif status == 'empty':
                parts.append(f'`empty` ({name}: http={p.get("http", 200)}, n=0)')
            elif status == 'fail':
                if p.get('weiboCode') is not None:
                    code = p['weiboCode']
                elif p.get('http') is not None:
                    code = p['http']
                else:
                    code = p.get('errorKind')
                parts.append(f'`fail` ({name}: {p.get("errorKind")}, code={code})')
            else:
                parts.append(f'`{status}` ({name}: {p.get("reason", "-")})')
        return '<br>'.join(parts)
    methods = set(row.get('methods') or ())
    if 'POST' in methods and 'GET' not in methods:
        return '写接口（手动专项）'
    return '未自动探针（只读）'


def write_reports(inventory, output):
    output.mkdir(parents=True, exist_ok=True)
    rows = inventory.export()
    (output / 'interfaces.json').write_text(
        json.dumps(rows, ensure_ascii=False, indent=2) + '\n',
        encoding='utf-8',
    )

    host_counts = {h: sum(1 for r in rows if r['host'] == h) for h in ('m.weibo.cn', 'weibo.com', 's.weibo.com', 'api.weibo.com')}
    verified_count = sum(1 for r in rows if r['verified_usable'])
    allowlisted_count = sum(1 for r in rows if r['allowlisted'])
    called_not_allowlisted = [
        r for r in rows if r['called_in_source'] and not r['allowlisted']
    ]
    allowlisted_not_called = [
        r for r in rows if r['allowlisted'] and not r['called_in_source']
    ]

    lines = [
        '# 微博客户端接口台账（v2）',
        '',
        '> 由 `tool/interface_inventory.py` 自动从 `lib/` 源码、传输层白名单及真机只读体检证据生成；现行运行时规则与特殊兼容约定见 [live-contracts.md](live-contracts.md)。',
        '',
        '## 一、汇总与覆盖统计',
        '',
        '| 维度 | 统计 |',
        '| --- | --- |',
        f'| 收录接口总数 | **{len(rows)}**（`m.weibo.cn`: {host_counts["m.weibo.cn"]} · `weibo.com`: {host_counts["weibo.com"]} · `s.weibo.com`: {host_counts["s.weibo.com"]} · `api.weibo.com`: {host_counts["api.weibo.com"]}） |',
        f'| 传输层白名单覆盖 | **{allowlisted_count} / {len(rows)}** 已列入 `WeiboTransport` / `WebImTransport` 白名单 |',
        f'| 最近真机实测通过（`pass` / `empty`） | **{verified_count}** 个独立接口路径（实测日期：`{inventory.probe_date or "未附带探针日志"}`） |',
    ]
    if inventory.probe_summary:
        s = inventory.probe_summary
        lines.append(
            f'| 体检样本总计（含多参数/空态对照） | 共 **{s.get("total", 0)}** 项：`pass` **{s.get("pass", 0)}** · `empty` **{s.get("empty", 0)}** · `fail` **{s.get("fail", 0)}** · `skipped` **{s.get("skipped", 0)}**（`circuitBroken={s.get("circuitBroken")}`） |'
        )
    lines.extend([
        '',
        '## 二、白名单与代码漂移核查',
        '',
        f'- **业务调用但未在标准静态白名单内（{len(called_not_allowlisted)} 项）**：'
        + (
            '无'
            if not called_not_allowlisted
            else ', '.join(f'`{r["host"]}{r["path"]}` ({", ".join(r["sources"])})' for r in called_not_allowlisted)
        ),
        f'- **仅见于白名单/待核查（{len(allowlisted_not_called)} 项）**：'
        + (
            '无'
            if not allowlisted_not_called
            else ', '.join(f'`{r["host"]}{r["path"]}`' for r in allowlisted_not_called)
        ),
        '',
        '## 三、按功能模块接口明细',
        '',
    ])

    by_module = {name: [] for name in MODULE_ORDER}
    for row in rows:
        by_module.setdefault(row['category'], []).append(row)

    for module in MODULE_ORDER:
        items = by_module.get(module)
        if not items:
            continue
        lines.extend([
            f'### {module}（{len(items)}）',
            '',
            '| 域名 | 路径 | 方法 | 白名单 | 关键参数（查询 / 表单） | 源码出处 | 真机实测状态 |',
            '| --- | --- | --- | --- | --- | --- | --- |',
        ])
        for row in items:
            q = ', '.join(row['query_parameters'])
            b = ', '.join(row['body_fields'])
            params = ' — ' if (not q and not b) else (f'{q or "—"} / {b}' if b else q)
            srcs = ', '.join(row['sources']) or (
                '仅白名单' if row['allowlisted'] else '—'
            )
            cells = [
                f'`{row["host"]}`',
                f'`{row["path"]}`',
                ', '.join(row['methods']),
                '是' if row['allowlisted'] else '否',
                params,
                srcs,
                _format_live_probe(row),
            ]
            lines.append('| ' + ' | '.join(c.replace('|', '\\|') for c in cells) + ' |')
        lines.append('')

    (output / 'interfaces.md').write_text('\n'.join(lines), encoding='utf-8')
    return len(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', action='append', default=[], type=Path)
    parser.add_argument('--har', action='append', default=[], type=Path)
    parser.add_argument('--js-url', action='append', default=[])
    parser.add_argument('--probe-log', action='append', default=[], type=Path)
    parser.add_argument('--probe-date', default=None)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    inventory = Inventory()
    for source in args.source:
        files = sorted(source.rglob('*')) if source.is_dir() else [source]
        for file in files:
            if file.is_file() and file.suffix in {'.dart', '.js', '.kt'}:
                inventory.source(file.read_text(encoding='utf-8'), file.name)
    for file in args.har:
        inventory.har(json.loads(file.read_text(encoding='utf-8')), file.name)
    for url in args.js_url:
        inventory.source(fetch_script(url), url)
    for file in args.probe_log:
        inventory.probe_log(
            file.read_text(encoding='utf-8'),
            file.name,
            probe_date=args.probe_date,
        )
    print(f'Wrote {write_reports(inventory, args.output)} discovered endpoints; no API requests were executed.')


if __name__ == '__main__':
    main()
