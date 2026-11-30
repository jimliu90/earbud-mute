#!/bin/bash
set -eu
cd "$(dirname "$0")"
awk '$2 == "EarbudMute.apk"' SHA256SUMS | shasum -a 256 -c -
adb=""
for candidate in "$HOME/Library/Application Support/Earbud Mute/tools/platform-tools/adb" \
        "${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb" \
        "$PWD/platform-tools/adb" "$(command -v adb || true)"; do
    if [[ -x "$candidate" && -f "$candidate" ]]; then adb="$candidate"; break; fi
done
if [[ -z "$adb" ]]; then
    echo "Download SDK Platform-Tools for Mac from https://developer.android.com/tools/releases/platform-tools"
    echo "Unzip it and put the platform-tools folder beside this installer, then open the installer again."
    exit 1
fi
if ! "$adb" -d get-state >/dev/null; then
    echo "Connect one unlocked Pixel with a USB data cable, turn on USB debugging and approve this Mac on the phone. Run this installer again."
    exit 1
fi
model="$("$adb" -d shell getprop ro.product.model | tr -d '\r\n')"
echo "Connected phone: $model"
if [[ "$model" != "Pixel 11" && "$model" != "Pixel 11 "* ]]; then
    echo "Connect the Pixel 11 to install this helper. This device reports a different model."
    exit 1
fi
"$adb" -d install --no-incremental -r EarbudMute.apk
"$adb" -d shell am start -n local.jim.earbudmute/.Main
echo "In Earbud Mute, enable mute and unmute once if it is off and allow Nearby devices if prompted. The app will resume after reboot and first unlock. You can disconnect USB and turn debugging off."
