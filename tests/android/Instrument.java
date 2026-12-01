package local.jim.earbudmute;
import android.app.Instrumentation;
import android.media.AudioManager;
import android.os.Bundle;
import java.io.*;
public final class Instrument extends Instrumentation {
    static void verify(boolean ok, String msg) { if (!ok) throw new AssertionError(msg); }
    @Override public void onCreate(Bundle args) {super.onCreate(args);start();}
    @Override public void onStart() {
        AudioManager audio=getTargetContext().getSystemService(AudioManager.class);
        boolean original=audio.isMicrophoneMute(); Bundle result=new Bundle();
        try {
            VolumeDownChecks.run();
            audio.setMicrophoneMute(false);
            verify(!audio.isMicrophoneMute(),"initial mic state");
            Listener.MicControl mic = new Listener.MicControl();
            verify(mic.apply(audio,true).contains("reports microphone muted")&&audio.isMicrophoneMute(),"first down-slide mutes");
            verify(mic.apply(audio,true).contains("reports microphone open")&&!audio.isMicrophoneMute(),"second down-slide opens owned mute");
            mic.apply(audio,false); mic.apply(audio,false); verify(audio.isMicrophoneMute(),"mute-only repeat");
            mic = new Listener.MicControl(); mic.apply(audio,true); verify(audio.isMicrophoneMute(),"pre-existing mute protected");
            result.putString("checks","PASS: volume decreases, restoration, duplicates, route transitions and Android microphone mute/unmute/readback and protection of pre-existing mute");
            finish(-1,result);
        } catch(Throwable e){result.putString("failure",e.toString());finish(0,result);}
        finally {audio.setMicrophoneMute(original);}
    }
}
