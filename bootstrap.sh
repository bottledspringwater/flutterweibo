#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! command -v flutter >/dev/null 2>&1; then
  echo '请先安装 Flutter SDK 并加入 PATH。' >&2
  exit 1
fi
# Generate native scaffolding in a temporary directory to preserve probe sources.
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
flutter create --no-pub --platforms=android,ios --project-name flutterweibo "$scratch/probe"
for platform in android ios; do
  if [ ! -d "$platform" ]; then
    cp -R "$scratch/probe/$platform" "$platform"
  fi
done
python3 - <<'PY'
from pathlib import Path
p = Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text()
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
    p.write_text(s)
PY
flutter pub get
flutter analyze
echo '初始化完成。启动手机模拟器后，运行 flutter devices 和 flutter run。'
