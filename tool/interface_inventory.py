#!/usr/bin/env python3
"""Passive Weibo endpoint inventory. Never invokes discovered API endpoints."""
import argparse
import json
import re
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit, parse_qsl

HOSTS = {'m.weibo.cn', 'weibo.com'}
ROOTS = ('api/', 'ajax/', 'message/', 'statuses/', 'feed/')
LITERAL = re.compile(r'''["']((?:https://(?:m\.weibo\.cn|weibo\.com)/|/?)(?:api|ajax|message|statuses|feed)/[A-Za-z0-9_./?=&%:-]+)["']''')
IDENTIFIER = re.compile(r'^[A-Za-z_][A-Za-z0-9_\[\].-]{0,63}$')

def endpoint(url, host=None):
    parts = urlsplit(url)
    host = parts.hostname or host
    path = parts.path.lstrip('/')
    if not path.startswith(ROOTS):
        return None
    if host is None:
        host = 'weibo.com' if path.startswith('ajax/') else 'm.weibo.cn'
    if host not in HOSTS:
        return None
    # Do not retain concrete IDs from observed URLs.
    path = '/' + re.sub(r'(?<=/)\d+(?=/|$)', ':id', path)
    return host, path

def category(path):
    for words, label in [
        (('message/',), '消息'), (('comments/',), '评论'),
        (('attitudes/',), '点赞'), (('repost',), '转发'),
        (('search',), '搜索'), (('profile/', 'users/'), '用户资料'),
        (('feed/', 'container/'), '信息流/内容入口'),
        (('config', 'login'), '会话/配置'), (('statuses/',), '微博内容')]:
        if any(word in path for word in words): return label
    return '待分类'

def names(values):
    return sorted({v for v in values if isinstance(v, str) and IDENTIFIER.fullmatch(v)})

class Inventory:
    def __init__(self):
        self.rows = {}

    def add(self, key, method, evidence, query=(), body=(), status=None):
        if key is None:
            return
        row = self.rows.setdefault(key, dict(host=key[0], path=key[1], category=category(key[1]), methods=set(),
            query_parameters=set(), body_fields=set(), http_statuses=set(), evidence=[],
            verified_usable=False))
        row['methods'].add(method)
        row['query_parameters'].update(names(query))
        row['body_fields'].update(names(body))
        if isinstance(status, int):
            row['http_statuses'].add(status)
        if evidence not in row['evidence']:
            row['evidence'].append(evidence)

    def source(self, text, label):
        for match in LITERAL.finditer(text):
            url = match.group(1)
            before = text[max(0, match.start()-60):match.start()]
            explicit = re.search(r'\.(get|post|put|delete|patch)\s*\(\s*$', before, re.I)
            method = explicit.group(1).upper() if explicit else 'UNKNOWN'
            self.add(endpoint(url), method,
                {'kind': 'source_literal', 'source': label, 'line': text.count('\n', 0, match.start())+1,
                 'host_inferred': not url.startswith('https://')},
                query=[k for k, _ in parse_qsl(urlsplit(url).query)])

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
            if method not in {'GET','POST','PUT','PATCH','DELETE','HEAD','OPTIONS'}:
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
                    if isinstance(value, dict): body += list(value)
                except (ValueError, TypeError):
                    pass
            self.add(key, method, {'kind': 'network_observed', 'source': label},
                query, body, entry.get('response', {}).get('status'))

    def export(self):
        result = []
        for _, row in sorted(self.rows.items()):
            output = {k: sorted(v) if isinstance(v, set) else v for k, v in row.items()}
            if len(output['methods']) > 1 and 'UNKNOWN' in output['methods']:
                output['methods'].remove('UNKNOWN')
            result.append(output)
        return result

def fetch_script(url):
    parts = urlsplit(url)
    if parts.scheme != 'https' or parts.hostname != 'h5.sinaimg.cn' or not parts.path.endswith('.js') or parts.query or parts.username:
        raise ValueError('Only explicit HTTPS .js URLs on h5.sinaimg.cn are allowed')
    # No authentication or cookies; reject redirects to keep retrieval bounded.
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl): return None
    opener = urllib.request.build_opener(NoRedirect)
    with opener.open(url, timeout=20) as response:
        data = response.read(8_000_001)
    if len(data) > 8_000_000: raise ValueError('Script exceeds 8 MB')
    return data.decode('utf-8')

def write_reports(inventory, output):
    output.mkdir(parents=True, exist_ok=True)
    rows = inventory.export()
    (output/'interfaces.json').write_text(json.dumps(rows, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
    lines = ['# 微博接口发现清单', '',
        '仅被动发现，不执行接口。HTTP 200 不代表业务成功；本清单不自动标记任何接口为已验证可用。',
        '相对路径的域名按路径规则推断，详见 JSON 的 host_inferred；动态拼接路径可能遗漏。', '',
        '| 功能（推断） | 域名 | 路径 | 方法 | 参数名（查询 / 表单） | HTTP 状态 | 证据 |',
        '|---|---|---|---|---|---|---|']
    for row in rows:
        observed = any(e['kind']=='network_observed' for e in row['evidence'])
        cells = [row['category'], row['host'], row['path'], ', '.join(row['methods']),
            ', '.join(row['query_parameters'])+' / '+', '.join(row['body_fields']),
            ', '.join(map(str,row['http_statuses'])) or '—',
            'HAR 中观察到请求' if observed else '源码路径，待验证']
        lines.append('| '+' | '.join(c.replace('|', '\\|') for c in cells)+' |')
    (output/'interfaces.md').write_text('\n'.join(lines)+'\n', encoding='utf-8')
    return len(rows)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', action='append', default=[], type=Path)
    parser.add_argument('--har', action='append', default=[], type=Path)
    parser.add_argument('--js-url', action='append', default=[])
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    inventory = Inventory()
    for source in args.source:
        files = sorted(source.rglob('*')) if source.is_dir() else [source]
        for file in files:
            if file.is_file() and file.suffix in {'.dart','.js','.kt'}:
                inventory.source(file.read_text(encoding='utf-8'), file.name)
    for file in args.har:
        inventory.har(json.loads(file.read_text(encoding='utf-8')), file.name)
    for url in args.js_url:
        inventory.source(fetch_script(url), url)
    print(f'Wrote {write_reports(inventory,args.output)} discovered endpoints; no API requests were executed.')

if __name__ == '__main__': main()
