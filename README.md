# Earbud Mute for Liberty 5 Pro

During a connected call, **slide down once on either stem to mute your microphone. Slide down again to unmute.** Give the helper a second when a call starts, and leave about a second between slides. Start at least one volume step above minimum.

| Control | During a Liberty call |
|---|---|
| Slide down | Toggle the microphone, including a mic that was already muted when you joined. The helper asks the host to restore the previous listening volume. |
| Slide up | Raise listening volume normally. |
| Hold, triple press, or change ANC on the case | Soundcore handles listening mode. The helper ignores ANC. |
| Double press | Soundcore’s native call handling. |

**Call entry in v2.6.** In toggle mode, the helper opens a muted native microphone once at the start of a session. On Pixel it watches for Android to enter call mode with the Liberty earbuds routed for audio (including a five-second routing grace period). On Mac it watches for an app to begin using the default Liberty microphone with Liberty output selected. This includes mic previews and recordings. A mute you choose afterward stays in effect until another gesture or manual change.

A helper that starts during an existing call waits for a swipe. A down-slide can now reopen a pre-muted microphone regardless of who muted it. Lowering call volume with a host button or slider has the same effect. Apps can also remember their own join-muted setting. On Pixel, show Meet’s microphone button and slide down to toggle that button. On Mac, use the app’s own mic button if the native mic is open and the app still shows muted.

**Mac Slack workaround.** If it takes two down-slides to toggle the mic, slide **up once** and resume using single down-slides. In the tested Slack call, raising the listening volume from step 8 to 9 of 15 restored one-slide behavior.

Outside calls, the Pixel keeps its normal volume controls. The Mac activates whenever an app uses the default Liberty microphone with the Liberty output selected, including a microphone preview. Both helpers detect a decrease in **host volume**. Lowering volume with the host’s own buttons or slider can therefore toggle mute too. At minimum volume a down-slide may produce no change. Slide up one step first. To lower listening volume during a call, pause the helper first.

## Recover or install

1. Open the [v2.6.0 recovery release](https://github.com/jimliu90/earbud-mute/releases/tag/v2.6.0). Under **Assets**, download and unzip **earbud-mute-2.6.0.zip** for the call-entry update. It contains the source, signed Pixel APK, Apple silicon Mac executable and both installers. The **README.md** asset includes the verified Mac Slack workaround.
2. On the Mac, pair the earbuds, select **soundcore Liberty 5 Pro** as the system input and output, select the same microphone in your call app, and open **Mac Earbud Mute.command**. It runs at login. You can close Terminal.
3. On the Pixel, pair the earbuds in Bluetooth settings. To install from a Mac, open **Settings → About phone** and tap **Build number** seven times. Enable **Settings → System → Developer options → USB debugging**, connect a USB data cable, unlock the phone and authorize the Mac. If the Mac needs Android Platform-Tools, unzip Google’s Mac download and put the **platform-tools** folder beside **Install on Pixel.command**. Double-click that installer. [Google’s Platform-Tools download](https://developer.android.com/tools/releases/platform-tools)
4. Open **Earbud Mute → Enable mute and unmute** on the Pixel. Allow Nearby devices to identify the call route. Notifications are optional. Enable Bluetooth call audio for the Liberty headset. The helper resumes after reboot and first unlock. Disconnect USB and turn off debugging when finished.
5. For standalone **Google Meet on Pixel**, use **Enable Google Meet button control**, choose **Earbud Mute for Google Meet** in Android Accessibility settings, and enable the service. During a meeting, keep Meet’s mic button accessible on screen. Removing its floating shortcut leaves the service available if the service switch stays on.
6. Verify with a private call on each device. Start with the call mic open and volume near halfway. Say “one,” slide down, say “two,” slide down again, then say “three.” Have the other endpoint confirm it heard only “one” and “three.” Check call volume after each slide. In desktop Teams, **Settings → Devices → Make a test call** provides private playback. Android’s host mute and an app’s microphone icon may differ.

**Stopping or recovering.** On the Pixel, **Stop listening** disables automatic startup until re-enabled. On the Mac, run `"./Mac Earbud Mute.command" --disable` and reopen the installer to enable it again. A down-slide in toggle mode can reopen an existing mute during a call. Use the call app’s mic button, **Unmute Android microphone**, or `./mac/earbud-mute-mac --unmute` for the Mac host mute.

## Compatibility and verification

Target setup: Soundcore Liberty 5 Pro D1203, earbuds **05.54**, case **01.54**, Pixel 11 running Android 17 build **CD1A.261005.003**, and an Apple silicon Mac. Versions 2.5 and 2.6 use Android call volume and Core Audio output volume. It opens no Soundcore control connection during normal operation, so the helper can coexist with the Soundcore app. The optional Mac command `./mac/earbud-mute-mac --check-link` reads firmware directly and may need Soundcore closed for the duration of the check.

Both stems previously produced a one-step decrease in a physical Pixel call. The Android and Mac detector tests cover a down-slide, an up-slide, volume restoration, repeated samples and a new baseline after a monitoring gap. The Mac self-test and the Android instrumentation also cover a mic already muted by someone else.

Jim confirmed slide-down mute and unmute on both the Pixel and Mac with v2.5.0. In a Mac Slack call at step 8, the helper restored 8 after each drop to 7. The next headset report repeated 8, so the helper saw a decrease only on the following slide. At step 9, four consecutive down-slides each dropped to 8, toggled the mic and restored 9. The Mac also logged six consecutive toggles at step 10.

The original shared TapMute 1.7 APK used Volume Down for Phone, Slack, Teams, Meet and Zoom by default. It tried to restore the previous volume, then toggled the Android microphone. Discord defaulted to media-playback or track changes. This project uses its own code and signing key. It does not request notification-reading, internet or microphone-recording permission.

Version 2.4 used ANC changes as its trigger. The earlier on-device call results and press-gesture experiments are in the [historical test record](https://github.com/jimliu90/earbud-mute/blob/d16a560/README.md). For key recovery and building updates, see [Maintenance and releases](MAINTENANCE.md).
