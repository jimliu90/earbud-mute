package local.jim.earbudmute;

import android.app.*;
import android.bluetooth.*;
import android.content.*;
import android.media.*;
import android.os.*;
import java.io.*;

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
    private BluetoothSocket socket;
    private String deviceAddress;
    private int routeID = -1;
    private long lastReply, nextAttempt;
    private Soundcore.Changes detector = new Soundcore.Changes();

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
    private boolean matches(AudioDeviceInfo route, String address) {
        if (!isHeadset(route) || address == null) return false;
        String reported = route.getAddress();
        if (reported != null && BluetoothAdapter.checkBluetoothAddress(reported.toUpperCase(java.util.Locale.ROOT))
            && !reported.equals("00:00:00:00:00:00") && !reported.equals("02:00:00:00:00:00"))
            return reported.equalsIgnoreCase(address);
        return Soundcore.NAME.equalsIgnoreCase(String.valueOf(route.getProductName()));
    }
    private void disconnect() {
        mic.ownsMute = false; MeetControls.reset();
        BluetoothSocket old = socket;
        socket = null; deviceAddress = null; routeID = -1;
        detector = new Soundcore.Changes(); settings = "";
        if (old != null) try { old.close(); } catch (IOException ignored) {}
    }
    private final Runnable poll = new Runnable() {
        @Override public void run() {
            try { tick(); }
            catch (SecurityException err) { disconnect(); status("Allow Nearby devices in Settings."); }
            catch (IOException | RuntimeException err) { disconnect(); status("Bluetooth unavailable. Retrying."); }
            handler.postDelayed(this,350);
        }
    };
    private void tick() throws IOException {
        long now = SystemClock.elapsedRealtime();
        if (!audio.isMicrophoneMute()) mic.ownsMute=false;
        AudioDeviceInfo route = callRoute();
        if (socket != null && (!matches(route,deviceAddress) || route.getId()!=routeID)) disconnect();
        if (!isHeadset(route)) { status(routeStatus(audio)); return; }
        if (socket != null) {
            if (now-lastReply > 5500) { disconnect(); nextAttempt = now+1800; status("No Bluetooth reply. Retrying."); }
            return;
        }
        if (now < nextAttempt) return;
        nextAttempt = now+2200;
        if (adapter == null || !adapter.isEnabled()) { status("Turn Bluetooth on."); return; }
        for (BluetoothDevice device : adapter.getBondedDevices()) {
            if (!Soundcore.NAME.equalsIgnoreCase(device.getName()) || !matches(route,device.getAddress())) continue;
            BluetoothSocket opened = device.createRfcommSocketToServiceRecord(Soundcore.SERVICE);
            socket = opened; deviceAddress = device.getAddress(); routeID = route.getId();
            lastReply = now; detector = new Soundcore.Changes();
            status("Connecting to the earbuds…");
            new Thread(() -> listen(opened),"Earbud mode monitor").start();
            return;
        }
        status("Select the paired soundcore Liberty 5 Pro for this call.");
    }
    private void listen(BluetoothSocket opened) {
        try {
            opened.connect();
            DataInputStream in = new DataInputStream(new BufferedInputStream(opened.getInputStream()));
            OutputStream out = opened.getOutputStream();
            while (true) {
                out.write(Soundcore.QUERY);
                Soundcore state;
                do { state = Soundcore.read(in); } while (state == null);
                Soundcore sample = state;
                long when = SystemClock.elapsedRealtime();
                handler.post(() -> onSample(opened, sample, when));
                Thread.sleep(700);
            }
        } catch (IOException | InterruptedException | RuntimeException err) {
            handler.post(() -> {
                if (socket == opened) { disconnect(); nextAttempt = SystemClock.elapsedRealtime()+1800; status("Bluetooth channel unavailable. Close the Soundcore app. Retrying."); }
            });
        } finally { try { opened.close(); } catch (IOException ignored) {} }
    }
    private void onSample(BluetoothSocket source, Soundcore sample, long when) {
        if (source != socket) return;
        AudioDeviceInfo route = callRoute();
        if (!matches(route,deviceAddress) || route.getId()!=routeID) { disconnect(); return; }
        if (!sample.ready() || when-lastReply>=2500) { mic.ownsMute=false; MeetControls.reset(); }
        lastReply=when;
        if (SystemClock.elapsedRealtime()-when>2000) { detector=new Soundcore.Changes(); mic.ownsMute=false; return; }
        settings=sample.description();
        if (!detector.receive(sample,when)) {
            if (last.startsWith("Connecting") || !sample.ready()) status(settings);
            return;
        }
        changes++;
        if (!armed) { status("Observed ambient-mode change " + changes + "."); return; }
        String meeting = MeetControls.gesture(toggle);
        status(meeting != null ? meeting : mic.apply(audio,toggle));
    }
    static final class MicControl {
        boolean ownsMute;
        String apply(AudioManager audio, boolean toggle) {
            try {
                boolean muted = audio.isMicrophoneMute();
                if (muted && (!toggle || !ownsMute)) return "Android microphone was already muted. It stays muted.";
                boolean target = !muted;
                audio.setMicrophoneMute(target);
                boolean confirmed = audio.isMicrophoneMute() == target;
                ownsMute = confirmed && target;
                if (!confirmed) return "Microphone change unconfirmed. Check the call.";
                return target ? "Android reports microphone muted." : "Android reports microphone open.";
            } catch (RuntimeException err) { ownsMute = false; return "Android declined the microphone change."; }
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
        mic.ownsMute = false;
        MeetControls.reset();
        detector = new Soundcore.Changes();
        refresh();
        return START_STICKY;
    }
    private Notification notification() {
        PendingIntent open = PendingIntent.getActivity(this,0,new Intent(this,Main.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this,1,new Intent(this,Listener.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this,"status").setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle(armed ? "Earbud mute enabled" : "Observing earbud mode").setContentText(last)
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(true)
            .addAction(new Notification.Action.Builder((android.graphics.drawable.Icon)null,"Stop",stop).build()).build();
    }
    private void status(String text) { if (!text.equals(last)) { last=text; refresh(); } }
    private void refresh() { getSystemService(NotificationManager.class).notify(1,notification()); }
    @Override public void onDestroy() {
        handler.removeCallbacksAndMessages(null); disconnect(); running=false; armed=false; toggle=false; last="Stopped.";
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
