# Maintaining Earbud Mute

## Release baseline

Version 2.4.0 preserves the signed APK installed on the Pixel (Android versionName 2.4, versionCode 6), and the arm64 Mac helper (bundle version 2.4, build 6). The downloadable ZIP preserves executable permissions. A clone of the tag also includes the compiled files. The README records call results separately for each host.

The Android application ID is `local.jim.earbudmute`. The SHA-256 fingerprint of its signing certificate is `f37889c12e0453a3a1b9990af5db46db3cbb9d0f4fb6980ddcec3d7832cabdd6`. The certificate fingerprint identifies the signer across APK versions. The file hashes in `SHA256SUMS` identify one build. macOS uses a local ad-hoc signature and a per-user LaunchAgent named `local.jim.earbudmute.mac`.

## Recover the Android signing key

An existing release can be installed directly from the ZIP. To produce an in-place Android update, recover the original signing material from the **Personal** vault of Jim’s personal 1Password account. Open the document **Earbud Mute — Android signing recovery**. It contains a ZIP with the keystore and password file used by the build.

On a clean Mac with the 1Password CLI installed and the personal account unlocked, use the following procedure. It stages the secret files outside the repository and stops if a local signing file already exists.

```bash
(
  set -eu
  umask 077
  keydir="$HOME/Library/Application Support/Earbud Mute/signing"
  mkdir -p "$keydir"
  chmod 700 "$keydir"
  test ! -e "$keydir/release.p12" && test ! -e "$keydir/keystore.pass" || {
    echo "A local signing file already exists. Check which key you have before restoring." >&2
    exit 1
  }
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  op document get 'Earbud Mute — Android signing recovery' \
    --account my.1password.com --vault Personal --out-file "$work/recovery.zip"
  unzip -q "$work/recovery.zip" release.p12 keystore.pass -d "$work"
  install -m 600 "$work/release.p12" "$keydir/release.p12"
  install -m 600 "$work/keystore.pass" "$keydir/keystore.pass"
)
```

Keep this vault accessible independently of the Mac and Pixel. Android checks the signing identity when updating an installed package. [Android app signing](https://developer.android.com/studio/publish/app-signing)

## Rebuild from source

The original build used an Apple silicon Mac, Apple Command Line Tools (Swift 6.1.2), JDK 21, Android SDK Platform 37.0 revision 2 and Android Build-Tools 37.0.0. Install the platform and build tools with the Android SDK Manager. From the repository root, set the paths to match your installation.

```bash
export JAVA_HOME="$(/usr/libexec/java_home -v 21)"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export ANDROID_JAR="$ANDROID_HOME/platforms/android-37.0/android.jar"
export BUILD_TOOLS="$ANDROID_HOME/build-tools/37.0.0"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
./build.sh
shasum -a 256 -c SHA256SUMS
"$BUILD_TOOLS/apksigner" verify --print-certs EarbudMute.apk
./mac/earbud-mute-mac --self-test
```

Compare the signer fingerprint with the baseline above before deploying. A rebuild can produce different file hashes. The tag retains the original installable files.

For Android instrumentation, start a disposable Android 17 emulator, get its serial from `adb devices`, and run `./tests/android/run.sh emulator-5554` with that serial and the same environment variables. This exercises status decoding and microphone mute ownership on the emulator. Use `--build-only` to compile and sign the test APK without running a device. To check automatic startup, enable mute and unmute on the emulator, reboot it, unlock it, and inspect the listener.

```bash
adb -s emulator-5554 shell dumpsys activity service local.jim.earbudmute/.Listener
```

Expect `running=true toggle=true` and `startSource=android.intent.action.BOOT_COMPLETED`. Select **Stop listening**, reboot again, and check that the listener stays off.

## Adapting to OS, app or firmware updates

For an independent mute control, validate the physical gesture on each host with
the previous helper stopped. In a connected private call with the Liberty mic
selected, compare the candidate button with triple press and both volume slides.
Confirm the candidate delivers a distinct event during the call and leaves the
earbuds in the same listening mode. An event observed only during music playback
does not establish call support.

Before publishing an independent-mute build, verify both directions with a
second endpoint. Check that ANC changes from the earbuds, case and Soundcore
app cannot mute an open mic or reopen a muted mic. The v2.4.0 tests below
describe the legacy listening-mode trigger.

| What changed | Where to investigate | How to verify |
|---|---|---|
| Earbud or case firmware | `android/Soundcore.java` and `mac/Link.m` decode status and check both earbud versions, case version, Easy Chat and listening mode. `tests/android/Instrument.java` contains a baseline frame. | Record all three versions. With no call active, use `./mac/earbud-mute-mac --check-link` to read the advertised state. Use observe mode for a new version during development. Verify mode reports after each hold, a stable baseline on reconnect, and both volume slides before extending the version checks on both platforms. |
| macOS or a Mac call app | `mac/EarbudMute.swift` checks the Liberty input/output, active capture and Core Audio mute state. `mac/Link.m` handles Bluetooth control. | Check the Bluetooth link outside a call, then select the Liberty mic in the app and run a private call. Confirm the first hold silences the remote end and the second restores speech. Check the app icon separately. |
| Android OS or Pixel model | `android/Listener.java` handles Bluetooth call routing, foreground service startup and mic ownership. `android/ResumeListener.java` restores the saved mode. The USB installer checks the device model. | Test boot and first unlock, both holds, both slides and reconnecting. Verify native Phone and a VoIP app with a second endpoint. Record a new model’s results before extending the installer model check. |
| Google Meet on Android | `android/MeetControls.java` matches the standalone Meet app’s microphone button by resource ID and English accessibility label. `android/res/xml/meet_access.xml` scopes the service to Meet. | Check the live button labels and resource ID in a private meeting. Confirm the icon and the other endpoint’s audio agree on mute and unmute. |

A fresh Bluetooth connection should establish a baseline silently. After a reconnect, verify a hold cannot open a microphone the helper did not mute in that session. Update the README call matrix with host, OS, earbud/case firmware, and the result actually confirmed by a listener or playback.

## Publish a new recovery release

1. For an Android app change, increment `android:versionCode` and `android:versionName` in `android/AndroidManifest.xml`. Update the Mac bundle version in `mac/Info.plist` for a Mac release. Record the changes and tested combinations.
2. Build and verify both files, review the diff and commit the source, installers, compiled files and `SHA256SUMS` together. Keep credentials in 1Password.
3. Tag that commit. Generate the ZIP from the tag, using the release number in the filename and folder. The example below names a future release 2.5.0. Supply the prepared release notes when publishing.

```bash
version=2.5.0
tag="v$version"
git tag -a "$tag" -m "Earbud Mute $version"
git push origin main "$tag"
mkdir -p dist
git archive --format=zip --prefix="earbud-mute-$version/" \
  --output="dist/earbud-mute-$version.zip" "$tag"
git show "$tag:EarbudMute.apk" > dist/EarbudMute.apk
gh release create "$tag" "dist/earbud-mute-$version.zip" dist/EarbudMute.apk \
  --verify-tag --title "Earbud Mute $version" --notes-file path/to/release-notes.md
```

4. Download the published ZIP into an empty folder. Verify `shasum -a 256 -c SHA256SUMS`, run the Mac self-test and check the APK signing certificate. Keep the previous release available for recovery.
