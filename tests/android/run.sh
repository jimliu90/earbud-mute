#!/bin/bash
# Compile the instrumentation and run it against the packaged APK on one emulator.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${JAVA_HOME:?Set JAVA_HOME to a JDK 17 or newer}"
: "${ANDROID_JAR:?Set ANDROID_JAR to the platform android.jar}"
: "${BUILD_TOOLS:?Set BUILD_TOOLS to the Android build-tools directory}"
export PATH="$JAVA_HOME/bin:$PATH"
serial="${1:-}"
case "$serial" in
    --build-only) ;;
    emulator-*) [[ "$(adb -s "$serial" shell getprop ro.kernel.qemu | tr -d '\r\n')" == 1 ]] || { echo "Select a running Android emulator." >&2; exit 2; } ;;
    *) echo "Usage: $0 <emulator-serial | --build-only>" >&2; exit 2 ;;
esac

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/app" "$work/tests" "$work/dex"
javac --release 17 -cp "$ANDROID_JAR" -d "$work/app" android/*.java
javac --release 17 -cp "$ANDROID_JAR:$work/app" -d "$work/tests" tests/android/Instrument.java tests/android/VolumeDownChecks.java
jar cf "$work/tests.jar" -C "$work/tests" .
"$BUILD_TOOLS/d8" --min-api 33 --classpath "$work/app" --lib "$ANDROID_JAR" --output "$work/dex" "$work/tests.jar"
"$BUILD_TOOLS/aapt2" link -I "$ANDROID_JAR" --manifest tests/android/AndroidManifest.xml -o "$work/tests.apk"
(cd "$work/dex" && zip -q "$work/tests.apk" classes.dex)
"$BUILD_TOOLS/zipalign" -f 4 "$work/tests.apk" "$work/aligned.apk"
keys="$HOME/Library/Application Support/Earbud Mute/signing"
"$BUILD_TOOLS/apksigner" sign --ks "$keys/release.p12" --ks-pass "file:$keys/keystore.pass" --out "$work/signed.apk" "$work/aligned.apk"
"$BUILD_TOOLS/apksigner" verify "$work/signed.apk"
if [[ "$serial" == --build-only ]]; then echo "Test APK built and signature verified."; exit 0; fi

adb -s "$serial" install --no-incremental -r EarbudMute.apk
adb -s "$serial" install --no-incremental -r "$work/signed.apk"
report="$(adb -s "$serial" shell am instrument -w local.jim.earbudmute.checks/local.jim.earbudmute.Instrument)"
echo "$report"
[[ "$report" == *"checks=PASS:"* && "$report" == *"INSTRUMENTATION_CODE: -1"* ]]
