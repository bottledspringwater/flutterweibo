#!/bin/bash
# Build an isolated Android arm64 release and round-trip an address in its Dart
# debug information. Then update normal Debug build outputs without installing.
# Usage: tool/verify_symbolication.sh NEW_LOG_DIRECTORY
set -euo pipefail

[[ $# == 1 ]] || { printf 'Usage: %s NEW_LOG_DIRECTORY\n' "$0" >&2; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd -P)
flutter=${FLUTTER:-/Users/yu/Documents/Codex/flutter-sdk/bin/flutter}
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
mkdir "$1"
logs=$(cd "$1" && pwd -P)
work=$(mktemp -d /tmp/weibo-symbol-check.XXXXXX)
cleanup() {
  local status=$?
  trap - EXIT
  trap '' INT TERM
  rm -rf "$work"
  date '+Finished %Y-%m-%d %H:%M:%S %z'
  printf 'Result: %s\n' "$status"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

date '+Started %Y-%m-%d %H:%M:%S %z'
"$flutter" --version > "$logs/flutter.txt"
{
  xcodebuild -version
  printf 'iOS device SDK: '
  xcrun --sdk iphoneos --show-sdk-version
  printf 'iOS simulator SDK: '
  xcrun --sdk iphonesimulator --show-sdk-version
  xcrun --find dsymutil
  xcrun --find dwarfdump
} | tee "$logs/ios-tools.txt"
dwarfdump=$(xcrun --find llvm-dwarfdump)

# Release outputs and generated build files stay outside the normal checkout.
mkdir "$work/project"
COPYFILE_DISABLE=1 rsync -rl \
  --exclude=.git --exclude=build --exclude=.dart_tool --exclude=.gradle \
  --exclude=.flutter-plugins-dependencies --exclude=local.properties \
  --exclude=Pods --exclude=.symlinks --exclude=ephemeral --exclude=Generated.xcconfig \
  --exclude=flutter_export_environment.sh --exclude=._\* "$root/" "$work/project/"
cd "$work/project"
"$flutter" pub get --offline > "$logs/pub.txt" 2>&1
"$flutter" build apk --release --obfuscate --target-platform android-arm64 \
  --split-debug-info="$work/symbols" > "$logs/release.txt" 2>&1
apk=build/app/outputs/flutter-apk/app-release.apk
mapping=build/app/outputs/mapping/release/mapping.txt
symbols="$work/symbols/app.android-arm64.symbols"
for artifact in "$apk" "$mapping" "$symbols"; do
  [[ -s $artifact ]] || { printf 'Missing output: %s\n' "$artifact" >&2; exit 1; }
done
grep -m 1 '^# compiler: R8' "$mapping" > "$logs/r8.txt"
(cd "$work" && shasum -a 256 "project/$apk" "project/$mapping" symbols/app.android-arm64.symbols) \
  | tee "$logs/artifacts.sha256"

# Resolve a machine address from a named application subprogram with concrete
# instructions. Feed Flutter only the address, with the name kept as the oracle.
method=''
address=''
for candidate in NewFollowersApi.fetch _WeiboProbeAppState.build _FeedProbePageState.build; do
  "$dwarfdump" --name="$candidate" "$symbols" > "$logs/dwarf.txt"
  address=$(python3 - "$logs/dwarf.txt" "$candidate" <<'PY'
import re
import sys

with open(sys.argv[1]) as source:
    for entry in re.split(r"(?=^0x[\da-f]+:)", source.read(), flags=re.M):
        if "DW_TAG_subprogram" not in entry or f'"{sys.argv[2]}"' not in entry:
            continue
        match = re.search(r"DW_AT_low_pc\s+\(0x([\da-f]+)\)", entry)
        if match and int(match[1], 16):
            print(f"{int(match[1], 16) + 4:x}")
            break
PY
)
  if [[ -n $address ]]; then
    method=$candidate
    break
  fi
done
[[ -n $method ]] || { printf 'No named Dart app frame found in DWARF.\n' >&2; exit 1; }
printf '    #00 abs %016x virt %016x libapp.so\n' "0x$address" "0x$address" > "$logs/obfuscated.txt"
"$flutter" symbolize -i "$logs/obfuscated.txt" -d "$symbols" > "$logs/symbolicated.txt"
grep -F "$method (" "$logs/symbolicated.txt" | grep -E '\.dart(:[0-9]+(:[0-9]+)?)?\)'
unzip -p "$apk" lib/arm64-v8a/libapp.so > "$work/libapp.so"
"$dwarfdump" --debug-info "$work/libapp.so" > "$logs/apk-dwarf.txt"
if grep -q 'DW_TAG_compile_unit' "$logs/apk-dwarf.txt"; then
  printf 'The APK includes full Dart debug information.\n' >&2
  exit 1
fi

cd "$root"
"$flutter" build apk --debug --no-pub > "$logs/debug-android.txt" 2>&1
"$flutter" build ios --simulator --debug --no-pub > "$logs/debug-ios.txt" 2>&1
[[ -s build/app/outputs/flutter-apk/app-debug.apk ]]
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' \
  build/ios/iphonesimulator/Runner.app/Info.plist) == com.flutterweibo.app ]]
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
aapt=$(find "$sdk/build-tools" -type f -name aapt | sort | tail -1)
"$aapt" dump badging build/app/outputs/flutter-apk/app-debug.apk > "$logs/debug-android-artifact.txt"
grep -F "package: name='com.flutterweibo.app' " "$logs/debug-android-artifact.txt"
printf 'Normal Android and iOS simulator Debug builds verified.\n'
