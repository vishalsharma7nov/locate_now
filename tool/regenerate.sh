#!/usr/bin/env bash
# Regenerates the Pigeon bridge (Dart, Kotlin JNI, Swift).
# JNIgen reads the compiled Kotlin, so: generate sources, compile Kotlin, generate again.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "1/3 Generating Dart, Kotlin and Swift sources"
# JNIgen fails here when the Kotlin API changed and is not compiled yet; step 3 retries it.
if ! fvm dart run pigeon --input pigeon/messages.dart; then
  echo "JNIgen step failed as expected for a changed API; continuing."
fi

echo "2/3 Compiling the plugin's Kotlin"
(cd example && fvm flutter pub get >/dev/null && cd android && ./gradlew -q :locate_now:compileReleaseKotlin)

echo "3/3 Generating JNI bindings"
fvm dart run pigeon --input pigeon/messages.dart

# pub.dev scores formatting, so the generated Dart is formatted like the rest.
fvm dart format lib/src/messages.g.dart lib/src/messages.native_interop.g.dart lib/src/messages.g.jni.dart >/dev/null
echo "Done."
