#!/usr/bin/env python3
"""List translation keys with no whole-identifier reference in Dart sources."""

import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent


def main():
    translations = [
        json.loads((ROOT / 'lib/l10n' / f'app_{locale}.arb').read_text(encoding='utf-8'))
        for locale in ('zh', 'en')
    ]
    zh, en = translations
    zh_keys = {key for key in zh if not key.startswith('@')}
    en_keys = {key for key in en if not key.startswith('@')}
    if zh_keys != en_keys:
        print(f'Keys only in zh: {sorted(zh_keys - en_keys)}', file=sys.stderr)
        print(f'Keys only in en: {sorted(en_keys - zh_keys)}', file=sys.stderr)
        return 1

    references = set()
    for directory in ('lib', 'test', 'integration_test'):
        if not (ROOT / directory).is_dir():
            continue
        for source in (ROOT / directory).rglob('*.dart'):
            if source.parent == ROOT / 'lib/l10n' and source.name.startswith('app_localizations'):
                continue
            references.update(re.findall(r'[A-Za-z_$][\w$]*', source.read_text(encoding='utf-8')))

    unreferenced = sorted(zh_keys - references)
    for key in unreferenced:
        print(f'{key}\t{zh[key]}\t{en[key]}')
    print(f'{len(unreferenced)} unreferenced of {len(zh_keys)} keys', file=sys.stderr)
    return int('--check' in sys.argv[1:] and bool(unreferenced))


if __name__ == '__main__':
    raise SystemExit(main())
