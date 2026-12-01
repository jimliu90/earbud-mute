package local.jim.earbudmute;

import android.Manifest;
import android.provider.Settings;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.media.AudioManager;
import android.os.*;
import android.view.*;
import android.widget.*;

public final class Main extends Activity {
    private TextView status;
    private Button observe, toggle, stop, unmute, pair;
    private String pending;
    private AudioManager audio;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable tick = new Runnable() {
        @Override public void run() { update(); handler.postDelayed(this, 500); }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        audio = getSystemService(AudioManager.class);
        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        int pad = (int) (20 * getResources().getDisplayMetrics().density);
        body.setPadding(pad, pad, pad, pad);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(body);
        setContentView(scroll);
        scroll.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return insets;
        });
        TextView help = new TextView(this);
        help.setText("During a Liberty call, slide down once on either stem to mute. Slide down again to unmute. Slide up raises listening volume. A down-slide needs at least one volume step above minimum.");
        body.addView(help);
        status = new TextView(this);
        status.setPadding(0,pad,0,pad);
        body.addView(status);
        observe = button(body,"Observe signals", () -> start(Listener.OBSERVE));
        toggle = button(body,"Enable mute and unmute", () ->
            new AlertDialog.Builder(this).setMessage("Earbud Mute opens the Android microphone once when a new call starts on your Liberty earbuds. A decrease in call volume, including the phone’s volume button, toggles mute and restores listening volume. A down-slide can reopen an already muted mic. Meet’s own mute button changes only when you swipe or press it.")
                .setNegativeButton("Cancel",null).setPositiveButton("Enable",(d,w) -> start(Listener.TOGGLE)).show());
        unmute = button(body,"Unmute Android microphone", () ->
            new AlertDialog.Builder(this).setMessage("Open the Android microphone now? The call app may also have its own mute.")
                .setNegativeButton("Cancel",null).setPositiveButton("Unmute",(d,w) -> {
                    try {
                        audio.setMicrophoneMute(false);
                        Listener.last = audio.isMicrophoneMute() ? "Android still reports mic muted." : "Android reports mic on.";
                    } catch (RuntimeException err) { Listener.last = "Android declined the unmute request."; }
                    update();
                }).show());
        pair = button(body,"Enable Google Meet button control", () -> startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)));
        stop = button(body,"Stop listening", () -> {
            Listener.saveMode(this, Listener.STOP);
            stopService(new Intent(this,Listener.class));
            update();
        });
    }

    private Button button(LinearLayout body, String label, Runnable action) {
        Button button = new Button(this);
        button.setText(label);
        button.setAllCaps(false);
        button.setOnClickListener(v -> action.run());
        body.addView(button);
        return button;
    }

    private void start(String mode) {
        if (checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
            pending = mode;
            requestPermissions(new String[]{Manifest.permission.BLUETOOTH_CONNECT},2);
            return;
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                && !getPreferences(MODE_PRIVATE).getBoolean("askedForStatus",false)) {
            getPreferences(MODE_PRIVATE).edit().putBoolean("askedForStatus",true).apply();
            pending = mode;
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},1);
        } else launch(mode);
    }

    @Override public void onRequestPermissionsResult(int code, String[] names, int[] grants) {
        super.onRequestPermissionsResult(code,names,grants);
        if (pending == null) return;
        String mode = pending;
        pending = null;
        if (code == 1) launch(mode);
        if (code == 2) {
            if (checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) start(mode);
            else Listener.last = "Nearby devices access is needed to identify the Liberty call route.";
        }
    }

    private void launch(String mode) {
        Listener.saveMode(this, mode);
        startForegroundService(new Intent(this,Listener.class).setAction(Listener.RESUME));
    }

    private void update() {
        boolean muted = audio.isMicrophoneMute();
        String state = !Listener.running ? "Stopped" : Listener.toggle ? "Mute and unmute enabled" : Listener.armed ? "Mute only enabled" : "Observing";
        boolean resume = !Listener.STOP.equals(Listener.savedMode(this));
        String value = state + " · " + Listener.routeStatus(audio) + "\nResume after reboot and first unlock: " + (resume ? "on" : "off") + "\nAndroid microphone " + (muted ? "muted" : "on")
            + "\nVolume decreases observed: " + Listener.changes + "\n" + Listener.settings + "\n" + Listener.last + (MeetControls.enabled() ? "\n" + MeetControls.report : "");
        if (!value.contentEquals(status.getText())) status.setText(value);
        pair.setText(MeetControls.enabled() ? "Google Meet button control enabled" : "Enable Google Meet button control");
        pair.setEnabled(!MeetControls.enabled());
        observe.setEnabled(!Listener.running || Listener.armed);
        toggle.setEnabled(!Listener.toggle);
        stop.setEnabled(Listener.running || resume);
        unmute.setEnabled(muted);
    }

    @Override protected void onResume() { super.onResume(); handler.post(tick); }
    @Override protected void onPause() { handler.removeCallbacks(tick); super.onPause(); }
}
