# Earbud Mute for Jim’s Liberty 5 Pro

**Recovery status for independent mute:** Keep v2.4.0 disabled if ANC and mute must work independently. That release uses a change in listening mode to toggle the microphone. Reinstalling it and enabling the helper restores the same behavior. The setup and call results below describe that earlier release.

The intended controls are a dedicated earbud gesture for mute/unmute, native triple press for Ambient Sound, and slides for volume. On firmware 05.54 with case 01.54, the Soundcore controls screen showed **Triple Press → Ambient Sound** and **Long Press → None** in the editable section. A separate **Call (Not Adjustable)** section assigned **Long Press → Reject Call / Switch Ambient Sound (during a Call)**. The two-second hold still switched listening mode in a connected call. An independent in-call mute gesture has yet to be verified on either host.

On the Pixel 11 with Earbud Mute stopped, Jim compared a left single squeeze mapped to Play/Pause with a two-second hold. Only the hold changed ANC during the call. Android entered communication mode and neither the Liberty input device nor the Bluetooth media-button log showed an in-call button command for either gesture. In the subsequent music control test, the Bluetooth log showed Play and Pause. This check covered those two Android input paths.

In a second Pixel call, a temporary read-only diagnostic also monitored Soundcore’s own Bluetooth messages. The earbuds reported both single-press slots set to None. A two-second hold produced a listening-mode notification and a corresponding status change. Single squeezes on the left and right, followed by spaced left squeezes, produced no repeatable button event across the three monitored paths. A separate message seen once near call setup did not recur with the repeated squeezes. The diagnostic was removed after the test. This result is specific to the tested Pixel setup.

In a follow-up Pixel call, Jim performed single tap, triple tap, slide up and slide down on the left earbud, then repeated the sequence on the right. Both times the Bluetooth call volume went from 8 to 9 and back to 8. Neither tap gesture produced a distinct input or media-button event, a repeatable Soundcore notification, or a reported listening-mode change. The same previously unexplained Bluetooth message appeared once shortly after the call connected and did not repeat for the second sequence. The test could observe host-visible effects, not individual finger contacts.

## How v2.4.0 works

During a **connected call**, squeeze and hold the control area on **either earbud stem for about two seconds**, then release. The earbud changes its listening mode. The helper on the device using the Liberty microphone detects that change and toggles its microphone.

| Control during a connected call | Result |
|---|---|
| Hold either stem for about two seconds | Mute your outgoing microphone. The earbuds also switch between listening modes. |
| Slide up | Increase what you hear. |
| Slide down | Decrease what you hear. |
| Hold again | Unmute if this helper muted the mic during the same connection. |

While an incoming call is **ringing**, the same hold rejects the call. Double press answers or ends a call. You can leave triple press unassigned. [Soundcore Liberty 5 Pro manual, page 6](https://salesforce-knowledge-download.s3.us-west-2.amazonaws.com/000034993/en_US/000034993.pdf#page=6)

## Recover on a replacement device

1. Sign in to GitHub as **jimliu90** and download the **earbud-mute** ZIP from [Releases](https://github.com/jimliu90/earbud-mute/releases/latest). For this tested setup, use [v2.4.0](https://github.com/jimliu90/earbud-mute/releases/tag/v2.4.0). Unzip it. The archive contains both tested binaries, their installers and the source.
2. For a replacement **Apple silicon Mac**, pair the earbuds, select them for sound input and output, and open **Mac Earbud Mute.command** from the extracted folder. The helper starts at login. Allow Bluetooth access if prompted.
3. For a replacement or wiped **Pixel 11**, pair the earbuds. If this Mac has no Android Platform-Tools, download **SDK Platform-Tools for Mac**, unzip it and place the entire **platform-tools** folder beside **Install on Pixel.command**. Then follow steps 3–5 below to install, arm the helper and grant Google Meet access. [Google’s Platform-Tools download](https://developer.android.com/tools/releases/platform-tools)
4. In Soundcore, confirm **Easy Chat** is off and check both earbud and case versions. A replacement set may ship with a different version. The tested pair reports **05.54 / 05.54** and case **01.54**.

The release can be restored without the signing key. For future builds, the key recovery procedure, tool versions, test runner and firmware update guide are in [Maintenance and releases](MAINTENANCE.md).

| Tested on version 2.4 and its preceding builds | Call results |
|---|---|
| Apple silicon MacBook Pro, macOS 26.5 | Slack and the Microsoft Teams test bot passed. Google Meet on Mac is unverified. |
| Pixel 11, Android 17, build CD1A.261005.003 | Phone, Slack and Google Meet passed. In Teams, Android registered both holds. Remote audio is unverified. |

## Set it up

1. In the Soundcore app, keep **Easy Chat off**. The helper checks this setting before responding. Close the Soundcore device controls after configuration so the helper can use the Bluetooth connection. Both hosts can stay paired.
2. **MacBook Pro.** In **System Settings → Sound**, choose **soundcore Liberty 5 Pro** for Input and Output. Choose the same devices in your calling app. Double-click **Mac Earbud Mute.command** once to enable background startup. The installer puts Earbud Mute in your personal Applications folder and registers it with macOS. You can close Terminal. The helper starts automatically whenever you sign in and waits for an app to use the Liberty mic. Allow Bluetooth access if macOS asks.
3. **Pixel 11.** In **Settings → About phone**, tap **Build number** seven times. In **Settings → System → Developer options**, enable **USB debugging**. Connect the unlocked Pixel to this Mac with a USB data cable. Approve the USB debugging prompt on your phone. Double-click **Install on Pixel.command** on the Mac. If the first run triggers the approval prompt, approve it and open the installer again.
4. In **Earbud Mute** on the Pixel, tap **Enable mute and unmute** and confirm. Allow **Nearby devices** so the helper can connect to your paired earbuds. Allow notifications if you want its status and Stop button in the notification shade. You can now disconnect the cable and turn off USB debugging. Version 2.4 resumes your selected mode after a reboot and your first unlock. **Stop listening** also turns off future automatic starts. When upgrading from 2.3, enable mute and unmute once in 2.4 to save your choice.
5. For the standalone Google Meet app on the Pixel, tap **Enable Google Meet button control** and enable **Earbud Mute for Google Meet** in Android Accessibility settings. Its event filter names only the Meet app. On a hold, it checks that Meet is the active window, locates its microphone button by resource ID and English accessibility label, presses it, then reads back that button’s state. Keep the meeting in the foreground with its controls visible. You can turn this service off in the same settings. Slack and ordinary phone calls use the basic helper.
6. Test the Mac and Pixel one at a time with their own calls. Select the Liberty headset for call audio and speak to a second endpoint. Give the helper a moment to connect, then hold either stem for two seconds. Confirm that you can still hear the other end and that they can no longer hear you. Repeat the hold and confirm your voice returns. The calling app’s mute icon can differ from the host microphone state. On the Pixel, verify with the Phone app and with each calling app you rely on.

**To open a mic that was already muted when the helper started, or if the Bluetooth connection dropped while muted**, run `./mac/earbud-mute-mac --unmute` from the extracted folder in Terminal on the Mac, or tap **Unmute Android microphone** in the Pixel helper. If the ongoing call is in Google Meet, its own microphone button also controls the meeting mute. A helper can leave the host mic muted after the call ends or after you stop it. To stop the Mac helper and disable automatic login startup, run `"./Mac Earbud Mute.command" --disable` from this folder. Opening **Mac Earbud Mute.command** again enables it. On the Pixel, tap **Stop listening** or uninstall it via **Settings → Apps**.

If Finder opens the script as text, open Terminal in the extracted folder and run the matching command.

```sh
"./Install on Pixel.command"
```

```sh
"./Mac Earbud Mute.command"
```

## Private Teams audio test

**Mac Teams passed the test-bot retest.** Jim confirmed the two-second hold worked after reconnecting the Liberty earbuds on the Mac. The Mac helper also logged one hold muting the earbud microphone and the next reopening it. In the first call, macOS had rejected the separate Bluetooth connection used to detect the hold. Call audio continued and the helper issued no mute command.

In the Mac Teams desktop app, choose **Settings → Devices → Make a test call** and select the Liberty microphone. The test bot plays back your speech. Say “one,” hold to mute, say “two,” hold to unmute, and say “three.” Only “one” and “three” should play back. [Microsoft’s test-call instructions](https://support.microsoft.com/en-US/Teams/calls-devices/manage-your-call-settings-in-microsoft-teams)

For a Pixel test, use a solo meeting from your own Teams calendar. Dismiss the invitation prompt. On the Pixel choose **Add this device**, enable its microphone and select the Liberty headset. On the Mac use the built-in speakers and mute the Mac mic. Listen on the Mac for the same spoken sequence. Meetings started in a customer channel or group chat can be visible to its members. [Joining on two devices](https://support.microsoft.com/en-us/teams/meetings/join-a-microsoft-teams-meeting-on-a-second-device)

On the Pixel, both holds in the initial Teams test reached the helper. Android reported muted and then open. Remote Teams audio still needs a listener or playback check.

If Mac call audio works but holds stop registering, you can check the control connection outside a call. End the call, leave the earbuds connected, and run this from Terminal. A successful check prints the two earbud versions, case version and current listening mode. It does not use the microphone.

```sh
./mac/earbud-mute-mac --check-link
```

If the check times out, end any active call. In the Mac Bluetooth menu disconnect **only the Liberty 5 Pro**, then reconnect it and repeat the check. On Jim’s Mac this restored two consecutive reads of **05.54 / 05.54 · case 01.54** after the Teams failure. A successful check confirms the gesture connection is available. Verify microphone audio separately in a call.

## What the helpers detect

Each helper reads the ambient sound setting from the earbuds over their Bluetooth serial service during a local call or microphone session. A fresh change mutes an open mic, or reopens one this helper muted in the current continuous microphone session. A listening-mode change from the Soundcore app or charging case can also toggle the mic, so avoid changing modes there during calls. The helper relinquishes permission to reopen the mic after a reconnect, a gap in fresh readings, or a mic route change. The initial connection, a reconnect, raising or lowering volume, and a repeated report of the same mode do not trigger it. The Mac can also see a mic preview or recording app using the default earbud input. On Android, a calling app must select a Bluetooth communication route and report call or communication audio mode. Mute affects apps using that host microphone. The other paired device handles its own calls through its own helper.

This build checks that left and right report **05.54** and the case reports **01.54**. A firmware update requires revalidation. The only Bluetooth message the runtime helpers send is a read-status request. On Android, the optional Meet integration uses the on-screen meeting button. They do not update firmware, store call audio or require an account. If the helper is reconnecting, use the call app’s mute until the earbuds respond. [Device protocol and touch-control measurements](https://github.com/Oppzippy/OpenSCQ30/pull/414#issuecomment-6549581971)

## Validation

- For automatic startup, macOS launched the signed local app with no Terminal attached. Its Bluetooth check read both earbuds and the case. Disabling and enabling the login job stopped and relaunched the helper. On the physical Pixel, version 2.4 resumed its saved toggle mode after an in-place app update and kept its Google Meet service enabled. An Android 17 emulator then rebooted and restored toggle mode from Android’s boot-completed broadcast. After **Stop listening**, a second reboot left it off.
- The actual Mac read both earbud versions, case version, Easy Chat state, ambient mode and triple-press assignments. The monitored in-call hold generated a sound-mode notification and a matching status change. In a real Slack call, the right-stem hold muted the Mac input and Slack showed muted. With the toggle build, Jim then confirmed a hold muted Slack and the next hold unmuted it. A triple squeeze did not reliably produce that signal in the call. After the test, both triple-press slots were restored and read back as unassigned.
- The replacement APK was installed, launched and exercised on Android 17. The permission flow started the Bluetooth foreground service. Instrumentation against the release tested status decoding with fields from Jim’s hardware, repeated modes, connection gaps, Easy Chat, checksum failures, and the real Android microphone mute and unmute operations. A pre-existing mute was preserved. On the physical Pixel 11 (Android 17 build CD1A.261005.003), version 2.1 installed and its foreground service ran in toggle mode. During a real phone call, Android routed audio to the Liberty Bluetooth headset and reported mic open → muted → open, with five seconds between the changes.
- On the physical Pixel, Jim confirmed that Slack and a native phone call both muted and unmuted. Google Meet continued transmitting with the ordinary Android mic API and with the experimental Telecom integration. In 2.3, the Meet-specific service pressed the actual meeting button and independently read it back in each direction. Jim confirmed that both the remote audio and the Meet icon toggled. The Android ongoing-call permission was reverted and the companion association removed.
- The original linked APK, **TapMute 1.7**, used a debug signing certificate and allowed debugging. Its default volume trigger could unmute the microphone on a second Volume Down in an Android 17 emulator call. Its optional notification listener has broader visibility than this task requires. The installer deploys the locally built replacement with a separate package name. If TapMute or another volume-based helper is already running, stop it to prevent it from acting on slides.
- The APK requests Nearby devices, audio settings, a connected-device foreground service, ordinary status notifications and permission to resume after boot. The optional Meet button service requires user-enabled Accessibility access. It requests no internet, microphone recording or notification-reading permission. Build 2.3 removed the unsuccessful ongoing-call integration. Android verifies the local release signature. The installer checks the SHA-256 in **SHA256SUMS** before installation.
- The Mac transport uses macOS IOBluetooth and Core Audio. The sources are in **mac/** and **android/**. The Android instrumentation verifier is in **tests/android/**. **build.sh** rebuilds both helpers on this Mac using a JDK, the API 37 android.jar, Android build-tools and the existing private release key under the user's Application Support folder. No signing material is included in this project.
