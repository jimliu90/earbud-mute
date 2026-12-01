package local.jim.earbudmute;

import android.app.*;
import android.bluetooth.*;
import android.content.*;
import android.media.*;
import android.os.*;

public final class Listener extends Service {
    static final String OBSERVE = "observe", ARM = "arm", TOGGLE = "toggle", STOP = "stop";
    static final String RESUME = "resume";
    static String savedMode(Context context) {
        return context.getSharedPreferences("listener", MODE_PRIVATE).getString("mode", STOP);
    }
    static void saveMode(Context context, String mode) {
        context.getSharedPreferences("listener", MODE_PRIVATE).edit().putString("mode", mode).apply();
    }
    static boolean running, armed, toggle;
    private final MicControl mic = new MicControl();
    static String last = "Stopped.", settings = "";
    static int changes;
    private AudioManager audio;
    private BluetoothAdapter adapter;
    private String startSource = "";
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final VolumeDown detector = new VolumeDown();
    private final CallEntry entry = new CallEntry();
    private int routeID = -1;
    private String routeAddress = "";
    private long routeSince, lastTick;
    private static final String LIBERTY = "soundcore Liberty 5 Pro";

    static boolean isCall(int mode) {
        return mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION
            || mode == AudioManager.MODE_CALL_REDIRECT || mode == AudioManager.MODE_COMMUNICATION_REDIRECT;
    }
    static boolean isHeadset(AudioDeviceInfo route) {
        return route != null && (route.getType() == AudioDeviceInfo.TYPE_BLUETOOTH_SCO || route.getType() == AudioDeviceInfo.TYPE_BLE_HEADSET);
    }
    static String routeStatus(AudioManager manager) {
        if (!isCall(manager.getMode())) return "Waiting for call audio";
        return isHeadset(manager.getCommunicationDevice()) ? "Bluetooth call audio" : "Select Liberty 5 Pro for call audio";
    }
    private AudioDeviceInfo callRoute() {
        return isCall(audio.getMode()) ? audio.getCommunicationDevice() : null;
    }
    private boolean isLiberty(AudioDeviceInfo route) {
        if (!isHeadset(route)) return false;
        if (LIBERTY.equalsIgnoreCase(String.valueOf(route.getProductName()))) return true;
        String address = route.getAddress();
        if (adapter == null || address == null || !BluetoothAdapter.checkBluetoothAddress(address)) return false;
        return LIBERTY.equalsIgnoreCase(adapter.getRemoteDevice(address).getName());
    }

    private void resetSession() {
        routeID = -1;
        routeAddress = "";
        detector.reset();
        MeetControls.reset();
        settings = "";
    }

    private final Runnable poll = new Runnable() {
        @Override public void run() {
            try { tick(); }
            catch (RuntimeException error) {
                resetSession();
                status("Cannot read call audio. Check Nearby devices access and the call route.");
            }
            handler.postDelayed(this, routeID < 0 ? 800 : 120);
        }
    };

    private void tick() {
        long now = SystemClock.elapsedRealtime();
        if (now - lastTick > 1000 && routeID >= 0) resetSession();
        lastTick = now;
        boolean inCall = isCall(audio.getMode());
        entry.observe(inCall, now);
        AudioDeviceInfo route = inCall ? audio.getCommunicationDevice() : null;
        if (!isHeadset(route)) {
            if (routeID >= 0) resetSession();
            status(routeStatus(audio));
            return;
        }
        if (routeID != route.getId() || !java.util.Objects.equals(routeAddress, route.getAddress())) {
            resetSession();
            if (!isLiberty(route)) {
                status("Select the Liberty 5 Pro for this call.");
                return;
            }
            routeID = route.getId();
            routeAddress = route.getAddress();
            routeSince = now;
            status("Connecting to Liberty call audio…");
        }
        if (entry.takeForLiberty(now) && armed && toggle && audio.isMicrophoneMute()) {
            AudioDeviceInfo current = callRoute();
            if (current != null && current.getId() == routeID
                    && java.util.Objects.equals(routeAddress, current.getAddress())) {
                String result = "Call entry: " + mic.open(audio);
                android.util.Log.i("EarbudMute", result);
                status(result);
            }
        }
        if (now - routeSince < 750) return; // Ignore initial route-volume synchronization.
        int volume = audio.getStreamVolume(AudioManager.STREAM_VOICE_CALL);
        int restore = detector.sample(volume, now);
        settings = "Liberty call volume " + volume;
        if (last.startsWith("Connecting")) status("Ready for Slide Down.");
        if (restore < 0) return;
        changes++;
        if (!armed) { status("Observed volume decrease " + changes + "."); return; }

        AudioDeviceInfo current = callRoute();
        if (current == null || current.getId() != routeID ||
                !java.util.Objects.equals(routeAddress, current.getAddress())) {
            resetSession();
            return;
        }
        boolean restored = true;
        try {
            if (audio.getStreamVolume(AudioManager.STREAM_VOICE_CALL) == volume)
                audio.setStreamVolume(AudioManager.STREAM_VOICE_CALL, restore, 0);
        } catch (RuntimeException denied) { restored = false; }
        // A Meet button can show open while a native mute still silences the call.
        // One unmute gesture must open both layers without flipping an open button off.
        boolean openNative = toggle && audio.isMicrophoneMute();
        String nativeResult = openNative ? mic.open(audio) : null;
        String meeting = MeetControls.gesture(toggle, openNative);
        String result;
        if (nativeResult != null) result = meeting == null ? nativeResult : nativeResult + " " + meeting;
        else result = meeting != null ? meeting : mic.apply(audio,toggle);
        status(restored ? result : result + " Android declined to restore call volume.");
    }
    static final class MicControl {
        String open(AudioManager audio) {
            return set(audio, false);
        }
        String apply(AudioManager audio, boolean toggle) {
            boolean muted = audio.isMicrophoneMute();
            if (muted && !toggle) return "Android microphone was already muted. It stays muted.";
            return set(audio, !muted);
        }
        private String set(AudioManager audio, boolean target) {
            try {
                audio.setMicrophoneMute(target);
                boolean confirmed = audio.isMicrophoneMute() == target;
                if (!confirmed) return "Microphone change unconfirmed. Check the call.";
                return target ? "Android reports microphone muted." : "Android reports microphone open.";
            } catch (RuntimeException err) { return "Android declined the microphone change."; }
        }
    }

    @Override public void onCreate() {
        super.onCreate();
        audio = getSystemService(AudioManager.class);
        adapter = getSystemService(BluetoothManager.class).getAdapter();
        getSystemService(NotificationManager.class).createNotificationChannel(new NotificationChannel("status","Earbud mute status",NotificationManager.IMPORTANCE_LOW));
        running = true;
        startForeground(1, notification());
        handler.post(poll);
    }
    @Override public int onStartCommand(Intent intent, int flags, int id) {
        startSource = intent == null ? "Android restarted listener" : intent.getAction();
        if (intent != null && STOP.equals(intent.getAction())) saveMode(this, STOP);
        String mode = savedMode(this);
        if (!TOGGLE.equals(mode) && !ARM.equals(mode) && !OBSERVE.equals(mode)) {
            stopSelf(id);
            return START_NOT_STICKY;
        }
        toggle = TOGGLE.equals(mode);
        armed = toggle || ARM.equals(mode);
        resetSession();
        refresh();
        return START_STICKY;
    }
    private Notification notification() {
        PendingIntent open = PendingIntent.getActivity(this,0,new Intent(this,Main.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this,1,new Intent(this,Listener.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this,"status").setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle(armed ? "Earbud mute enabled" : "Observing call volume").setContentText(last)
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(true)
            .addAction(new Notification.Action.Builder((android.graphics.drawable.Icon)null,"Stop",stop).build()).build();
    }
    private void status(String text) { if (!text.equals(last)) { last=text; refresh(); } }
    private void refresh() { getSystemService(NotificationManager.class).notify(1,notification()); }
    @Override public void onDestroy() {
        handler.removeCallbacksAndMessages(null); resetSession(); running=false; armed=false; toggle=false; last="Stopped.";
        stopForeground(STOP_FOREGROUND_REMOVE); super.onDestroy();
    }
    @Override protected void dump(java.io.FileDescriptor fd, java.io.PrintWriter writer, String[] args) {
        writer.println("running=" + running + " toggle=" + toggle + " changes=" + changes + " " + last);
        writer.println("resumeMode=" + savedMode(this) + " startSource=" + startSource);
        writer.println(settings);
        writer.println("Meet button service=" + MeetControls.enabled() + " " + MeetControls.report);
    }
    @Override public IBinder onBind(Intent intent) { return null; }
}
