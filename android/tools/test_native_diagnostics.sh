#!/bin/sh
set -eu
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
java_dir=${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}
kotlin_compiler=${KOTLINC:-/Applications/Android Studio.app/Contents/plugins/Kotlin/kotlinc/bin/kotlinc}
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/weibo-native-tests.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
JAVA_HOME="$java_dir" "$kotlin_compiler" \
  "$project_dir/app/src/main/kotlin/com/flutterweibo/app/NativeDiagnosticsCore.kt" \
  "$project_dir/app/src/test/kotlin/com/flutterweibo/app/NativeDiagnosticsCoreTest.kt" \
  -include-runtime -d "$test_dir/native-tests.jar"
"$java_dir/bin/java" -jar "$test_dir/native-tests.jar"
