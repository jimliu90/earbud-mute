# Maintaining Earbud Mute

## Release baseline

Version 2.6.0 contains the signed Pixel APK (Android versionName 2.6, versionCode 8) and the arm64 Mac helper (bundle version 2.6, build 8). The downloadable ZIP preserves executable permissions. A clone of the tag also includes the compiled files. The README records call results separately for each host.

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

For Android instrumentation, start a disposable Android 17 emulator, get its serial from `adb devices`, and run `./tests/android/run.sh emulator-5554` with that serial and the same environment variables. This exercises volume-down detection, one-time call entry and reopening an inherited mute on the emulator. Use `--build-only` to compile and sign the test APK without running a device. To check automatic startup, enable mute and unmute on the emulator, reboot it, unlock it, and inspect the listener.

```bash
adb -s emulator-5554 shell dumpsys activity service local.jim.earbudmute/.Listener
```

Expect `running=true toggle=true` and `startSource=android.intent.action.BOOT_COMPLETED`. Select **Stop listening**, reboot again, and check that the listener stays off.

## Adapting to OS, app or firmware updates

Use both earbuds on each host at a volume above minimum. Verify two down-slides mute then unmute the remote audio and restore the prior listening level. End the first call with the native mic muted. Join a second call and verify that the native mic starts open. Mute during the second call and check it stays muted. Test up-slides, ANC changes, and leaving the call for unintended mic changes. Repeat while music is playing outside a call. Lowering volume using the host controls during a call can also trigger the feature.

| Layer | Where to check |
|---|---|
| Earbud or case firmware | Read the three versions in Soundcore. Compare physical down-slides against the host’s call volume. The optional Mac firmware reader in `mac/Link.m` is independent of the mute handler. |
| Pixel | `android/Listener.java` checks the Liberty communication route and reads and restores voice-call volume. `android/VolumeDown.java` handles edges and duplicate suppression. Test native Phone and the VoIP apps you use. |
| Pixel Google Meet | `android/MeetControls.java` matches the standalone Meet app’s visible microphone button by resource ID and English accessibility label. Verify the icon and remote audio. |
| Mac | `mac/EarbudMute.swift` watches Core Audio virtual main output volume while the Liberty input is in use. Recheck readable/writable volume, host mute and remote audio after a macOS update. |
| Automatic startup | Boot and unlock the Pixel, then check the service. Log in on the Mac and check the LaunchAgent. Verify a restart during an active call leaves the mic alone until a down-slide. |

## Publish a new recovery release

1. For an Android app change, increment `android:versionCode` and `android:versionName` in `android/AndroidManifest.xml`. Update the Mac bundle version in `mac/Info.plist` for a Mac release. Record the changes and tested combinations.
2. Build and verify both files, review the diff and commit the source, installers, compiled files and `SHA256SUMS` together. Keep credentials in 1Password.
3. Tag that commit. Generate the ZIP from the tag, using the release number in the filename and folder. The example below uses release 2.6.0. Supply the prepared release notes when publishing.

```bash
version=2.6.0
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
