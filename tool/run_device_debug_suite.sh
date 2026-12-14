#!/bin/bash
# Usage: tool/run_device_debug_suite.sh --device SERIAL [--logs NEW_DIR] [--include-media-probes]
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }
usage() { die "Usage: $0 --device SERIAL [--logs NEW_DIR] [--include-media-probes]"; }

[[ ${1:-} == --device && $# -ge 2 && -n $2 && $2 != --* ]] || usage
device=$2
shift 2
logs=
include_media=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --logs)
      [[ $# -ge 2 && -z $logs && -n $2 && $2 != --* ]] || usage
      logs=$2
      shift 2
      ;;
    --include-media-probes)
      [[ $include_media == 0 ]] || usage
      include_media=1
      shift
      ;;
    *) usage ;;
  esac
done

root=$(cd "$(dirname "$0")/.." && pwd -P)
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
flutter=${FLUTTER:-/Users/yu/Documents/Codex/flutter-sdk/bin/flutter}
adb="$ANDROID_HOME/platform-tools/adb"
normal=com.flutterweibo.app
debugtest=$normal.debugtest
config=android/app/build.gradle.kts

[[ -d $ANDROID_HOME && -x $adb ]] || die "Android SDK or adb is unavailable at $ANDROID_HOME."
[[ -x $flutter ]] || die "Flutter is unavailable at $flutter."
[[ -x $JAVA_HOME/bin/java ]] || die "Java is unavailable at $JAVA_HOME."
aapt=$(find "$ANDROID_HOME/build-tools" -type f -name aapt | sort | tail -1)
[[ -x $aapt ]] || die "Android build-tools aapt is unavailable."
"$adb" -s "$device" get-state | grep -qx device ||
  die "ADB device '$device' is unavailable or unauthorized."

if [[ -z $logs ]]; then
  logs=$(mktemp -d "/tmp/weibo-device-debug-logs.XXXXXX")
else
  mkdir -- "$logs" || die "Logs directory must be new: $logs"
fi
logs=$(cd "$logs" && pwd -P)
printf 'Device: %s\nLogs: %s\n' "$device" "$logs"

# Include retained packages when checking the temporary ID. A transport or
# package manager error is distinct from a successful empty result.
package_listing() {
  "$adb" -s "$device" shell pm list packages "$@" | tr -d '\r'
}
require_debug_absent() {
  local packages
  packages=$(package_listing -u "$debugtest") || return 1
  if grep -Fxq "package:$debugtest" <<< "$packages"; then
    printf 'Package %s already exists on %s. Leaving it untouched.\n' "$debugtest" "$device" >&2
    return 1
  fi
}
require_debug_absent || die "Could not establish that the debug-test package is absent."

normal_identity() {
  local paths dump
  paths=$("$adb" -s "$device" shell pm path "$normal" | tr -d '\r') || return 1
  grep '^package:' <<< "$paths" || return 1
  dump=$("$adb" -s "$device" shell dumpsys package "$normal" | tr -d '\r') || return 1
  awk -v package="$normal" '
    /^  Package \[/ { in_package = index($0, "Package [" package "]") > 0 }
    in_package && /^[[:space:]]+(appId|userId|dataDir|firstInstallTime|lastUpdateTime|signatures|versionCode)=/ {
      print
      split($1, kv, "=")
      seen[kv[1]] = 1
    }
    in_package && /^[[:space:]]+User [0-9]+:.*ceDataInode=/ {
      for (i = 1; i <= NF; i++)
        if ($i ~ /^ceDataInode=/) { print "User", $2, $i; seen["ceDataInode"] = 1 }
    }
    in_package && /^[[:space:]]+ceDataInode=/ { print; seen["ceDataInode"] = 1 }
    END {
      if (!(seen["appId"] || seen["userId"]) || !seen["dataDir"] ||
          !seen["firstInstallTime"] || !seen["lastUpdateTime"] ||
          !seen["ceDataInode"] || !seen["signatures"] || !seen["versionCode"])
        exit 1
    }
  ' <<< "$dump"
}

normal_present=0
normal_packages=$(package_listing "$normal") || die "Could not query the normal package."
if grep -Fxq "package:$normal" <<< "$normal_packages"; then
  normal_present=1
  normal_identity > "$logs/normal-before.txt" ||
    die "Could not record the normal package identity. See $logs/normal-before.txt."
fi
(cd "$root" && shasum -a 256 "$config") > "$logs/config.sha256"
work=$(mktemp -d "/tmp/weibo-device-debug.XXXXXX")
project=$work/project
armed=0
wake_pid=

cleanup() {
  local status=$? packages
  trap - EXIT
  trap '' INT TERM
  set +e
  if [[ -n $wake_pid ]]; then
    kill "$wake_pid" 2>/dev/null
    wait "$wake_pid" 2>/dev/null
  fi
  if [[ $armed == 1 ]]; then
    if packages=$(package_listing -u "$debugtest"); then
      if grep -Fxq "package:$debugtest" <<< "$packages"; then
        "$adb" -s "$device" uninstall "$debugtest" || status=1
      fi
    else
      status=1
    fi
    if require_debug_absent; then
      printf 'Temporary app absent: %s\n' "$debugtest"
    else
      printf 'Temporary app removal check failed: %s\n' "$debugtest" >&2
      status=1
    fi
  fi
  if [[ $normal_present == 1 ]]; then
    if normal_identity > "$logs/normal-after.txt" &&
       cmp -s "$logs/normal-before.txt" "$logs/normal-after.txt"; then
      printf 'Normal app identity unchanged: %s\n' "$normal"
    else
      printf 'Normal app identity check failed: %s\n' "$normal" >&2
      status=1
    fi
  fi
  (cd "$root" && shasum -a 256 -c "$logs/config.sha256") || status=1
  if [[ $armed == 1 ]]; then
    "$adb" -s "$device" shell input keyevent KEYCODE_SLEEP >/dev/null 2>&1 || true
    "$adb" -s "$device" shell dumpsys power | tr -d '\r' |
      awk '/mWakefulness=/ {print; found = 1} END {if (!found) exit 1}' |
      tee "$logs/power.txt" || status=1
  fi
  cd "$root" || status=1
  rm -rf "$work" || status=1
  printf 'Result: %s\nLogs: %s\n' "$status" "$logs"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir "$project"
# Mirror the synthetic probe isolation. Exclude signing properties and all
# previous build outputs, so Flutter can only launch the isolated debug app.
COPYFILE_DISABLE=1 rsync -rl \
  --exclude=.git --exclude=.agents --exclude=.codex --exclude=.aws --exclude=build --exclude=.dart_tool --exclude=.gradle \
  --exclude=.flutter-plugins-dependencies --exclude=local.properties \
  --exclude=key.properties --exclude='*.jks' --exclude='*.keystore' \
  --exclude=Pods --exclude=.symlinks --exclude=ephemeral --exclude=Generated.xcconfig \
  --exclude=flutter_export_environment.sh --exclude=._\* "$root/" "$project/"

cd "$project"
shasum -a 256 -c "$logs/config.sha256"
python3 - "$config" "$normal" "$debugtest" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
data = path.read_bytes()
old = f'applicationId = "{sys.argv[2]}"'.encode()
new = f'applicationId = "{sys.argv[3]}"'.encode()
pattern = rb'(?m)^([ \t]*)' + re.escape(old) + rb'([ \t]*)$'
if len(re.findall(pattern, data)) != 1 or new in data or path.resolve() != Path.cwd() / path:
    raise SystemExit(f"Unexpected applicationId configuration in {path}")
path.write_bytes(re.sub(pattern, lambda match: match[1] + new + match[2], data))
PY

# The native OEM auto-start row is valid on supported non-AOSP devices.
manufacturer=$("$adb" -s "$device" shell getprop ro.product.manufacturer | tr -d '\r')
fingerprint=$("$adb" -s "$device" shell getprop ro.build.fingerprint | tr -d '\r')
expect_no_auto_start=false
case "$manufacturer:$fingerprint" in
  Google:*|google:*|*:*aosp*|*:*generic*) expect_no_auto_start=true ;;
esac
printf '%s\n%s\n' "$manufacturer" "$fingerprint" > "$logs/device.txt"

entry=integration_test/_device_debug_runner_test.dart
[[ ! -L integration_test && ! -e $entry && ! -L $entry ]] || die "Temporary integration entry already exists."
{
  printf "import 'v126_device_debug_suite_test.dart' as suite;\n"
  if [[ $include_media == 1 ]]; then
    printf "import 'live_photo_prepare_test.dart' as live;\n"
    printf "import 'stream_mux_live_test.dart' as stream;\n"
  fi
  printf '\nvoid main() {\n  suite.main(expectNoAutoStart: %s);\n' "$expect_no_auto_start"
  if [[ $include_media == 1 ]]; then
    printf '  live.main();\n  stream.main();\n'
  fi
  printf '}\n'
} > "$entry"

"$flutter" pub get --offline > "$logs/pub.txt" 2>&1 ||
  die "Flutter dependency setup failed. See $logs/pub.txt."
"$flutter" build apk --debug --no-pub --target-platform android-arm64 -t "$entry" \
  > "$logs/build.txt" 2>&1 || die "Debug build failed. See $logs/build.txt."
apk=build/app/outputs/flutter-apk/app-debug.apk
"$aapt" dump badging "$apk" > "$logs/artifact.txt"
grep -Fq "package: name='$debugtest' " "$logs/artifact.txt" ||
  die "APK package ID is not $debugtest."
grep -qx 'application-debuggable' "$logs/artifact.txt" ||
  die "APK is not debuggable."

# Recheck after the build, before Flutter can install or replace anything.
require_debug_absent || die "Refusing to launch over an existing debug-test package."
dimensions=$("$adb" -s "$device" shell wm size | tr -d '\r' |
  awk '/(Physical|Override) size:/ { size = $NF } END { print size }')
[[ $dimensions =~ ^([0-9]+)x([0-9]+)$ ]] || die "Could not read device display size."
width=${BASH_REMATCH[1]}
height=${BASH_REMATCH[2]}
armed=1
"$adb" -s "$device" shell input keyevent KEYCODE_WAKEUP
"$adb" -s "$device" shell wm dismiss-keyguard
"$adb" -s "$device" shell input swipe "$((width / 2))" "$((height * 4 / 5))" \
  "$((width / 2))" "$((height * 3 / 5))" 180

# Flutter may spend another screen-timeout interval rebuilding before launch.
# Wake only if needed and avoid changing the device's display settings.
while sleep 2; do
  if "$adb" -s "$device" shell dumpsys power | tr -d '\r' |
      awk '/mWakefulness=/ && !/mWakefulness=Awake/ { sleeping = 1 }
           END { exit !sleeping }'; then
    "$adb" -s "$device" shell input keyevent KEYCODE_WAKEUP || break
    "$adb" -s "$device" shell wm dismiss-keyguard || break
  fi
done > "$logs/wake.txt" 2>&1 &
wake_pid=$!

test_status=0
"$flutter" test --no-pub --no-uninstall -d "$device" --reporter json "$entry" \
  > "$logs/tests.jsonl" 2> "$logs/tests.stderr" || test_status=$?
summary_status=0
python3 - "$logs/tests.jsonl" "$include_media" <<'PY' | tee "$logs/summary.txt" || summary_status=$?
import json
import sys

# 44 device tests, plus the Live Photo test and six stream variants on request.
expected = 44 + 7 * int(sys.argv[2])
names, results = {}, {}
success = False
started = False
with open(sys.argv[1], encoding="utf-8") as logfile:
    for line in logfile:
        try:
            event = json.loads(line)
        except ValueError:
            # Flutter can interleave build and device output with the reporter.
            continue
        if not isinstance(event, dict):
            continue
        kind = event.get("type")
        if kind == "start":
            started = True
        elif kind == "testStart":
            names[event["test"]["id"]] = event["test"]["name"]
        elif kind == "testDone" and not event["hidden"]:
            results[event["testID"]] = (
                "SKIP" if event["skipped"]
                else "PASS" if event["result"] == "success"
                else "FAIL"
            )
        elif kind == "done":
            success = event["success"] is True

for test_id, result in results.items():
    print(f"{result} {names.get(test_id, f'test ID {test_id}')}")
passed, failed, skipped = (list(results.values()).count(key)
                           for key in ("PASS", "FAIL", "SKIP"))
print(f"{passed} passed, {failed} failed, {skipped} skipped (expected {expected})")
sys.exit(0 if started and success and expected > 0 and passed == expected
         and failed == skipped == 0 else 1)
PY
[[ $test_status == 0 && $summary_status == 0 ]] ||
  die "Device tests failed or produced incomplete results. See $logs."
