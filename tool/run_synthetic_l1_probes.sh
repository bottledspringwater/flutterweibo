#!/bin/bash
# Run only reviewed, account-free media probes from a separate Flutter checkout.
# Usage: tool/run_synthetic_l1_probes.sh --device DEVICE --logs NEW_DIR TEST...
# DEVICE is an emulator serial (emulator-NNNN) or a booted iOS simulator UUID.
# TEST paths must be the exact repository-relative paths on the whitelist.
# The JSON log contains individual results. The console log records cleanup.
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }
[[ ${1:-} == --device && ${3:-} == --logs && $# -ge 5 ]] ||
  die "Usage: $0 --device DEVICE --logs NEW_DIR TEST..."
device=$2
logs=$4
shift 4
live=integration_test/live_photo_prepare_test.dart
stream=integration_test/stream_mux_live_test.dart
tests=()
for test_path in "$@"; do
  case $test_path in
    "$live"|"$stream") ;;
    *) die "Synthetic probe not allowed: $test_path" ;;
  esac
  for selected in "${tests[@]+"${tests[@]}"}"; do
    [[ $test_path != "$selected" ]] || die "Duplicate probe: $test_path"
  done
  tests+=("$test_path")
done

root=$(cd "$(dirname "$0")/.." && pwd -P)
flutter=${FLUTTER:-/Users/yu/Documents/Codex/flutter-sdk/bin/flutter}
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
adb="$sdk/platform-tools/adb"
android=android/app/build.gradle.kts
ios=ios/Runner.xcodeproj/project.pbxproj

if [[ $device =~ ^emulator-[0-9]+$ ]]; then
  platform=android
  normal=com.flutterweibo.app
  "$adb" -s "$device" get-state | grep -qx device
  [[ $("$adb" -s "$device" shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]] ||
    die "Device is not an emulator."
elif [[ $device =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]]; then
  platform=ios
  normal=com.flutterweibo.app
  xcrun simctl list devices booted -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
sys.exit(not any(row["udid"].lower() == sys.argv[1].lower() and row["state"] == "Booted"
                 for runtime in devices.values() for row in runtime))
' "$device" || die "Device is not a booted iOS simulator."
else
  die "Only an Android emulator serial or iOS simulator UUID is allowed."
fi
synthetic=$normal.syntheticl1

installed_identity() {
  if [[ $platform == android ]]; then
    "$adb" -s "$device" shell pm path "$1" | tr -d '\r' | grep '^package:' || return 1
    "$adb" -s "$device" shell dumpsys package "$1" |
      awk '/^[[:space:]]+(appId|userId|dataDir|firstInstallTime|lastUpdateTime|ceDataInode)=/ {print}
           /User [0-9]+:.*ceDataInode=/ {
             for (i=1;i<=NF;i++) if ($i ~ /^ceDataInode=/) print $2, $i
           }'
  else
    xcrun simctl get_app_container "$device" "$1" app 2>/dev/null || return 1
    xcrun simctl get_app_container "$device" "$1" data 2>/dev/null || return 1
  fi
}
normal_before=$(installed_identity "$normal") || die "Cannot identify the normal app installation."
if installed_identity "$synthetic" >/dev/null; then
  die "The synthetic ID is already installed. Use the prior run's cleanup record."
fi
mkdir "$logs"
logs=$(cd "$logs" && pwd -P)
work=$(mktemp -d "/tmp/weibo-synthetic-l1.XXXXXX")
project=$work/project
armed=0
cleanup() {
  local status=$?
  trap - EXIT
  trap '' INT TERM
  set +e
  if [[ $armed == 1 ]]; then
    if installed_identity "$synthetic" >/dev/null; then
      if [[ $platform == android ]]; then
        "$adb" -s "$device" uninstall "$synthetic" || status=1
      else
        xcrun simctl uninstall "$device" "$synthetic" || status=1
      fi
    fi
    if installed_identity "$synthetic" >/dev/null; then
      printf 'Temporary app still installed: %s\n' "$synthetic" >&2
      status=1
    else
      printf 'Temporary app absent: %s\n' "$synthetic"
    fi
    for config in "$android" "$ios"; do
      cp "$work/original/$config" "$project/$config" || status=1
    done
    (cd "$project" && shasum -a 256 -c "$logs/config.sha256") || status=1
    (cd "$root" && shasum -a 256 -c "$logs/config.sha256") || status=1
    if installed_identity "$normal" > "$logs/normal-after.txt" &&
        cmp -s "$logs/normal-before.txt" "$logs/normal-after.txt"; then
      printf 'Normal app package and data container identity unchanged: %s\n' "$normal"
    else
      printf 'Normal app installation identity check failed: %s\n' "$normal" >&2
      status=1
    fi
  fi
  rm -rf "$work"
  date '+Finished %Y-%m-%d %H:%M:%S %z'
  printf 'Result: %s\n' "$status"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

date '+Started %Y-%m-%d %H:%M:%S %z'
printf 'Device: %s\nNormal: %s\nSynthetic: %s\n' "$device" "$normal" "$synthetic"
printf '%s\n' "$normal_before" > "$logs/normal-before.txt"
(cd "$root" && shasum -a 256 "$android" "$ios") > "$logs/config.sha256"
(cd "$root" && shasum -a 256 "${tests[@]}" test/fixtures/stream_media_fixture.dart \
  tool/run_synthetic_l1_probes.sh pubspec.yaml pubspec.lock) > "$logs/sources.sha256"
mkdir "$project"
# No previously built application can be picked up by Flutter's launcher.
COPYFILE_DISABLE=1 rsync -rl \
  --exclude=.git --exclude=build --exclude=.dart_tool --exclude=.gradle \
  --exclude=.flutter-plugins-dependencies --exclude=local.properties \
  --exclude=Pods --exclude=.symlinks --exclude=ephemeral --exclude=Generated.xcconfig \
  --exclude=flutter_export_environment.sh --exclude=._\* "$root/" "$project/"
for config in "$android" "$ios"; do
  mkdir -p "$work/original/$(dirname "$config")"
  cp "$project/$config" "$work/original/$config"
done
armed=1
cd "$project"
shasum -a 256 -c "$logs/config.sha256"
# Match complete settings and require their expected count. RunnerTests retain
# their own ID. Android keeps the Kotlin namespace for native plugin discovery.
python3 - "$android" "$ios" <<'PY'
from pathlib import Path
import sys

for name, old, new, expected in (
    (sys.argv[1], 'applicationId = "com.flutterweibo.app"',
     'applicationId = "com.flutterweibo.app.syntheticl1"', 1),
    (sys.argv[2], 'PRODUCT_BUNDLE_IDENTIFIER = com.flutterweibo.app;',
     'PRODUCT_BUNDLE_IDENTIFIER = com.flutterweibo.app.syntheticl1;', 3),
):
    path = Path(name)
    data = path.read_bytes()
    if data.count(old.encode()) != expected or new.encode() in data:
        raise SystemExit(f"Unexpected bundle configuration in {path}")
    path.write_bytes(data.replace(old.encode(), new.encode()))
PY

entry=integration_test/synthetic_l1_runner_test.dart
[[ ! -e $entry ]] || die "Synthetic entry point already exists."
for index in "${!tests[@]}"; do
  printf "import '%s' as probe%s;\n" "${tests[$index]##*/}" "$index" >> "$entry"
done
printf 'void main() {\n' >> "$entry"
for index in "${!tests[@]}"; do
  printf '  probe%s.main();\n' "$index" >> "$entry"
done
printf '}\n' >> "$entry"

verify_build() {
  if [[ $platform == android ]]; then
    local aapt apk=build/app/outputs/flutter-apk/app-debug.apk
    aapt=$(find "$sdk/build-tools" -type f -name aapt | sort | tail -1)
    [[ -n $aapt ]] || die "Android build-tools aapt is unavailable."
    "$aapt" dump badging "$apk" > "$logs/artifact.txt"
    sed -n '1p' "$logs/artifact.txt" | grep -F "package: name='$synthetic' " ||
      die "APK identity is not the synthetic ID."
    "${aapt%/*}/apksigner" verify --print-certs "$apk" >> "$logs/artifact.txt"
  else
    local app=build/ios/iphonesimulator/Runner.app actual
    actual=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
    [[ $actual == "$synthetic" ]] || die "iOS app identity is not the synthetic ID."
    printf 'CFBundleIdentifier=%s\n' "$actual" | tee "$logs/artifact.txt"
    codesign -dvv "$app" >> "$logs/artifact.txt" 2>&1
  fi
}

"$flutter" --version > "$logs/flutter.txt"
"$flutter" pub get --offline > "$logs/pub.txt" 2>&1
if [[ $platform == android ]]; then
  "$adb" -s "$device" shell getprop ro.build.version.sdk > "$logs/os.txt"
  "$flutter" build apk --debug --no-pub --target-platform android-arm64 -t "$entry" \
    > "$logs/build.txt" 2>&1
else
  xcrun simctl list devices booted > "$logs/os.txt"
  "$flutter" build ios --simulator --debug --no-pub -t "$entry" > "$logs/build.txt" 2>&1
fi
# Validate the compiled app before Flutter can start any device operation.
verify_build
"$flutter" test --no-pub --no-uninstall -d "$device" --reporter json "$entry" \
  > "$logs/tests.jsonl" 2> "$logs/tests.stderr"
verify_build
python3 - "$logs/tests.jsonl" "${tests[@]}" <<'PY'
import json
import sys

expected = set()
for path in sys.argv[2:]:
    if path.endswith("live_photo_prepare_test.dart"):
        expected.add("native Live Photo preparation retains both resources")
    else:
        expected.update(f"native complete {kind} stream retains tracks and duration"
                        for kind in ("ts", "split", "silent", "dash", "aes", "dash-cut"))
names = {}
passed = set()
success = False
with open(sys.argv[1]) as logfile:
    for line in logfile:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event["type"] == "testStart":
            names[event["test"]["id"]] = event["test"]["name"]
        elif event["type"] == "testDone" and not event["hidden"]:
            if event["result"] != "success" or event["skipped"]:
                raise SystemExit(f"Probe failed or skipped: {names[event['testID']]}")
            passed.add(names[event["testID"]])
        elif event["type"] == "done":
            success = event["success"]
if not success or passed != expected:
    raise SystemExit(f"Unexpected probe results: {sorted(passed)}; expected {sorted(expected)}")
print(f"{len(passed)} passed, 0 failed, 0 skipped")
for name in sorted(passed):
    print(name)
PY
