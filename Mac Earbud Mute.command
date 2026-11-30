#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

label=local.jim.earbudmute.mac
domain="gui/$(id -u)"
service="$domain/$label"
plist="$HOME/Library/LaunchAgents/$label.plist"
app="$HOME/Applications/Earbud Mute.app"
binary="Contents/MacOS/earbud-mute-mac"

case "${1:---enable}" in
    --disable)
        launchctl disable "$service"
        if launchctl print "$service" >/dev/null 2>&1; then launchctl bootout "$service"; fi
        echo "Mac earbud mute is off. It will stay off after login until enabled again."
        exit 0 ;;
    --status)
        exec launchctl print "$service" ;;
    --enable) ;;
    *) echo "Use --enable, --disable or --status." >&2; exit 2 ;;
esac

awk '$2 == "mac/earbud-mute-mac"' SHA256SUMS | shasum -a 256 -c -
umask 077
mkdir -p "$HOME/Applications" "$(dirname "$plist")"
stage="$(mktemp -d "$HOME/Applications/.earbud-mute.XXXXXXXX")"
trap 'if [[ ! -e "$stage/previous.app" ]]; then rm -rf "$stage"; fi' EXIT
candidate="$stage/Earbud Mute.app"
mkdir -p "$candidate/Contents/MacOS"
install -m 755 mac/earbud-mute-mac "$candidate/$binary"
install -m 644 mac/Info.plist "$candidate/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$candidate" >/dev/null
codesign --verify --strict "$candidate"

job="$stage/job.plist"
plutil -create xml1 "$job"
plutil -insert Label -string "$label" "$job"
plutil -insert ProgramArguments -xml '<array/>' "$job"
plutil -insert ProgramArguments.0 -string "$app/$binary" "$job"
plutil -insert ProgramArguments.1 -string --background "$job"
plutil -insert RunAtLoad -bool YES "$job"
plutil -insert KeepAlive -bool YES "$job"
plutil -insert ThrottleInterval -integer 10 "$job"
plutil -lint "$job" >/dev/null

if [[ -e "$app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)" != "$label" ]]; then
    echo "Another application occupies $app. Installation stopped." >&2; exit 1
fi
if ! diff -qr "$candidate" "$app" >/dev/null 2>&1 || ! cmp -s "$job" "$plist"; then
    if launchctl print "$service" >/dev/null 2>&1; then launchctl bootout "$service"; fi
    if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
    if ! mv "$candidate" "$app"; then
        if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$app"; fi
        exit 1
    fi
    install -m 600 "$job" "$plist.next"
    mv -f "$plist.next" "$plist"
    rm -rf "$stage/previous.app"
fi
launchctl enable "$service"
if ! launchctl print "$service" >/dev/null 2>&1; then launchctl bootstrap "$domain" "$plist"; fi
echo "Mac earbud mute is enabled. It runs in the background now and after login. You can close Terminal."
