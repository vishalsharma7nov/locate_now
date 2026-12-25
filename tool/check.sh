#!/usr/bin/env bash
# Runs every check: format, analyzer, Dart, Kotlin and Swift unit tests, and a
# check that the generated bridge matches pigeon/messages.dart.
# Usage: tool/check.sh [ios-simulator-id]   (Swift tests are skipped without an id)
set -euo pipefail
cd "$(dirname "$0")/.."
SIMULATOR="${1:-}"
MIN_COVERAGE=90

echo "== Format"
fvm dart format --output=none --set-exit-if-changed lib test example/lib example/test example/integration_test \
  packages/locate_now_button/lib packages/locate_now_button/test \
  packages/locate_now_button/example/lib packages/locate_now_button/example/test
echo "== Analyze";      fvm flutter analyze
echo "== Dart tests";   fvm flutter test --coverage
echo "== Dart coverage (generated code and the browser-only web file excluded)"
awk -F'[:,]' -v min="$MIN_COVERAGE" '
  /^SF:/ { skip = ($2 ~ /\.g\.|native_interop|locate_now_web\.dart/) }
  /^LF:/ { if (!skip) total += $2 }
  /^LH:/ { if (!skip) hit += $2 }
  END {
    pct = total ? 100 * hit / total : 0
    printf "%d of %d lines covered (%.1f%%), minimum %d%%\n", hit, total, pct, min
    if (pct < min) exit 1
  }' coverage/lcov.info
echo "== Example tests"; (cd example && fvm flutter test)
echo "== Kotlin tests"; (cd example/android && ./gradlew -q :locate_now:testDebugUnitTest)
echo "== locate_now_button (Dart, example, Kotlin)"
(cd packages/locate_now_button && fvm flutter analyze && fvm flutter test)
(cd packages/locate_now_button/example && fvm flutter test)
(cd packages/locate_now_button/example/android && ./gradlew -q :locate_now_button:testDebugUnitTest)

if [ -n "$SIMULATOR" ]; then
  echo "== Swift tests"
  # Flutter copies the plugin's Swift package into build/; refresh it first.
  (cd example && fvm flutter build ios --simulator --debug --config-only >/dev/null)
  (cd example/ios && xcodebuild test -quiet -workspace Runner.xcworkspace -scheme Runner \
    -destination "platform=iOS Simulator,id=$SIMULATOR" -only-testing:RunnerTests)
else
  echo "== Swift tests skipped (pass an iOS simulator id to run them)"
fi

echo "== Generated code is up to date"
generated_sums() {
  find lib/src android/src/main/kotlin darwin/locate_now/Sources tool/pigeon -type f -name "*.g.*" -o -name "*_config.dart" | sort | xargs shasum
}
before="$(generated_sums)"
tool/regenerate.sh >/dev/null
if [ "$before" != "$(generated_sums)" ]; then
  echo "Generated code was stale: run tool/regenerate.sh and commit the result." >&2
  exit 1
fi
echo "All checks passed."
