package local.jim.earbudmute;

import android.accessibilityservice.AccessibilityService;
import android.os.*;
import android.view.accessibility.*;
import java.util.List;

public final class MeetControls extends AccessibilityService {
    private static final String MEET = "com.google.android.apps.tachyon";
    private static final String MIC = MEET + ":id/majorca_audio_input";
    private static MeetControls service;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private boolean seenMeeting, pending;
    static String report = "";

    @Override protected void onServiceConnected() { service = this; }
    @Override public void onAccessibilityEvent(AccessibilityEvent event) {}
    @Override public void onInterrupt() { reset(); }
    @Override public void onDestroy() { reset(); if (service == this) service = null; super.onDestroy(); }
    static boolean enabled() { return service != null; }

    // Only called for a Liberty call-volume decrease during a local Bluetooth call.
    // A null result routes the gesture to the ordinary host-microphone handler.
    static String gesture(boolean toggle, boolean openingNativeMic) {
        return service == null ? null : service.press(toggle, openingNativeMic);
    }
    static void reset() {
        if (service == null) return;
        service.handler.removeCallbacksAndMessages(null);
        service.seenMeeting = service.pending = false;
        report = "";
    }
    private AccessibilityNodeInfo meetRoot() {
        AccessibilityNodeInfo root = getRootInActiveWindow();
        if (root == null || !MEET.contentEquals(root.getPackageName() == null ? "" : root.getPackageName())) return null;
        return root;
    }
    private AccessibilityNodeInfo microphone(AccessibilityNodeInfo root) {
        if (root == null) return null;
        List<AccessibilityNodeInfo> nodes = root.findAccessibilityNodeInfosByViewId(MIC);
        if (nodes.size()!=1) return null;
        AccessibilityNodeInfo node = nodes.get(0);
        return node.isEnabled() && node.isClickable() && node.isVisibleToUser() ? node : null;
    }
    // The label describes the action offered by the button, hence the current state is its inverse.
    private Boolean isMuted(AccessibilityNodeInfo button) {
        if (button == null || button.getContentDescription() == null) return null;
        String label = button.getContentDescription().toString().trim();
        if (label.equalsIgnoreCase("Turn microphone off")) return false;
        if (label.equalsIgnoreCase("Turn microphone on")) return true;
        return null;
    }
    private String press(boolean toggle, boolean openingNativeMic) {
        AccessibilityNodeInfo root = meetRoot();
        if (root == null && !seenMeeting) return null;
        AccessibilityNodeInfo button = microphone(root);
        Boolean muted = isMuted(button);
        if (muted == null) {
            return report = "Open the Meet meeting and show its microphone control.";
        }
        seenMeeting = true;
        if (pending) return report = "Waiting for the Meet button.";
        if (openingNativeMic && !muted) return report = "Meet’s microphone button is already open.";
        if (muted && !toggle) return report = "Meet was already muted. It stays muted.";
        boolean target = !muted;
        if (!button.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return report = "Meet declined the button press.";
        pending = true;
        report = target ? "Pressed Meet’s mute button." : "Pressed Meet’s unmute button.";
        handler.postDelayed(() -> verify(target,0),160);
        return report;
    }
    private void verify(boolean expected, int attempts) {
        if (!pending) return;
        Boolean actual = isMuted(microphone(meetRoot()));
        if (actual != null && actual == expected) {
            pending = false;
            report = expected ? "Meet’s own button confirms muted." : "Meet’s own button confirms unmuted.";
        } else if (attempts < 6) {
            handler.postDelayed(() -> verify(expected,attempts+1),180);
            return;
        } else {
            pending=false; report="Could not confirm Meet’s microphone state. Check the Meet button.";
        }
        Listener.last=report;
    }
}
