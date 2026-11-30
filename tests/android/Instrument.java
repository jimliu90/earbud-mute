package local.jim.earbudmute;
import android.app.Instrumentation;
import android.media.AudioManager;
import android.os.Bundle;
import java.io.*;
public final class Instrument extends Instrumentation {
    static void verify(boolean ok, String msg) { if (!ok) throw new AssertionError(msg); }
    static byte[] sample(int mode, int easy, boolean mapped) throws IOException {
        // Replay the non-identifying settings read on Jim's actual 05.54 / 01.54 unit.
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        b.write(new byte[]{9,-1,0,0,1,1,1,0,0,1,1,1,2,1,1});
        for (int tag : new int[]{5,6,9}) { b.write(tag); b.write(5); b.write((tag==9?"01.54":"05.54").getBytes("US-ASCII")); }
        b.write(new byte[]{17,2,(byte)(mapped?4:15),15,18,2,4,15,27,4,8,(byte)easy,0,32,36,3,(byte)mode,2,0});
        byte[] raw = java.util.Arrays.copyOf(b.toByteArray(),b.size()+1);
        raw[7]=(byte)raw.length; int sum=0; for(byte v:raw)sum+=v; raw[raw.length-1]=(byte)sum;return raw;
    }
    static Soundcore decode(byte[] bytes) throws IOException {return Soundcore.read(new DataInputStream(new ByteArrayInputStream(bytes)));}
    @Override public void onCreate(Bundle args) {super.onCreate(args);start();}
    @Override public void onStart() {
        AudioManager audio=getTargetContext().getSystemService(AudioManager.class);
        boolean original=audio.isMicrophoneMute(); Bundle result=new Bundle();
        try {
            Soundcore.Changes detector=new Soundcore.Changes();
            Soundcore normal=decode(sample(2,9,true)), transparency=decode(sample(1,9,true));
            verify(normal.ready()&&normal.box.equals("01.54"),"unit settings");
            verify(!detector.receive(normal,1000),"baseline");
            verify(!detector.receive(normal,1700),"volume-only/unchanged");
            verify(detector.receive(transparency,2400),"mode change");
            verify(!detector.receive(normal,6000),"observation gap");
            verify(!detector.receive(decode(sample(1,73,true)),6700),"Easy Chat");
            verify(!detector.receive(normal,7400),"baseline after Easy Chat");
            verify(detector.receive(decode(sample(1,9,false)),8100),"hold works with triple press unassigned");
            byte[] broken=sample(1,9,true);broken[broken.length-1]++;
            try {decode(broken);throw new AssertionError("checksum");} catch(IOException expected){}
            audio.setMicrophoneMute(false);
            verify(!audio.isMicrophoneMute(),"initial mic state");
            Listener.MicControl mic = new Listener.MicControl();
            verify(mic.apply(audio,true).contains("reports microphone muted")&&audio.isMicrophoneMute(),"first hold mutes");
            verify(mic.apply(audio,true).contains("reports microphone open")&&!audio.isMicrophoneMute(),"second hold opens owned mute");
            mic.apply(audio,false); mic.apply(audio,false); verify(audio.isMicrophoneMute(),"mute-only repeat");
            mic = new Listener.MicControl(); mic.apply(audio,true); verify(audio.isMicrophoneMute(),"pre-existing mute protected");
            result.putString("checks","PASS: captured fields, mode transition, volume independence, gaps, unassigned triple press, Easy Chat, bad checksum and Android microphone mute/unmute/readback and protection of pre-existing mute");
            finish(-1,result);
        } catch(Throwable e){result.putString("failure",e.toString());finish(0,result);}
        finally {audio.setMicrophoneMute(original);}
    }
}
