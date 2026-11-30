#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
: "${JAVA_HOME:?Set JAVA_HOME to a JDK 17 or newer}"
: "${ANDROID_JAR:?Set ANDROID_JAR to the Android 17 platform android.jar}"
: "${BUILD_TOOLS:?Set BUILD_TOOLS to an Android SDK build-tools directory}"
export PATH="$JAVA_HOME/bin:$PATH"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes" "$work/dex"
javac --release 17 -cp "$ANDROID_JAR" -d "$work/classes" android/*.java
jar cf "$work/code.jar" -C "$work/classes" .
"$BUILD_TOOLS/d8" --min-api 33 --lib "$ANDROID_JAR" --output "$work/dex" "$work/code.jar"
"$BUILD_TOOLS/aapt2" compile --dir android/res -o "$work/resources.zip"
"$BUILD_TOOLS/aapt2" link "$work/resources.zip" -I "$ANDROID_JAR" --manifest android/AndroidManifest.xml -o "$work/app.zip"
(cd "$work/dex" && zip -q "$work/app.zip" classes.dex)
"$BUILD_TOOLS/zipalign" -f 4 "$work/app.zip" "$work/aligned.apk"
keydir="$HOME/Library/Application Support/Earbud Mute/signing"
"$BUILD_TOOLS/apksigner" sign --ks "$keydir/release.p12" --ks-pass "file:$keydir/keystore.pass" --v4-signing-enabled false --out "$work/EarbudMute.apk" "$work/aligned.apk"
"$BUILD_TOOLS/apksigner" verify -v "$work/EarbudMute.apk"
clang -Wall -Wextra -fobjc-arc -c mac/Link.m -o "$work/link.o"
swiftc -O -import-objc-header mac/Link.h mac/EarbudMute.swift "$work/link.o" -framework IOBluetooth -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker mac/Info.plist -o "$work/earbud-mute-mac"
"$work/earbud-mute-mac" --self-test
mv "$work/EarbudMute.apk" .
mv "$work/earbud-mute-mac" mac/
shasum -a 256 EarbudMute.apk mac/earbud-mute-mac > SHA256SUMS
