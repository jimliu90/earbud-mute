package local.jim.earbudmute;

import java.io.DataInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.UUID;

final class Soundcore {
    // SDP service actually advertised by Jim's D1203. Other SPP services on it handle unrelated functions.
    static final UUID SERVICE = UUID.fromString("0cf12d31-fac3-4553-bd80-d6832e7b3956");
    static final String NAME = "soundcore Liberty 5 Pro";
    static final byte[] QUERY = {8,(byte)238,0,0,0,1,1,10,0,2};
    static final String[] MODES = {"Noise Cancelling","Transparency","Normal","Adaptive"};
    String left = "?", right = "?", box = "?";
    int mode = -1, easyChat = -1;
    boolean ready() {
        return left.equals("05.54") && right.equals("05.54") && box.equals("01.54")
            && easyChat == 0 && mode >= 0;
    }
    String description() {
        String hint = "";
        if (!left.equals("05.54") || !right.equals("05.54") || !box.equals("01.54")) hint = " · Version mismatch";
        else if (easyChat != 0) hint = " · Turn off Easy Chat in Soundcore";
        return left + " / " + right + " · case " + box + " · " + (mode < 0 ? "Unknown mode" : MODES[mode]) + hint;
    }
    static Soundcore read(DataInputStream input) throws IOException {
        byte[] header = new byte[9];
        input.readFully(header);
        int size = (header[7]&255) + ((header[8]&255)<<8);
        if (!Arrays.equals(header,0,5,new byte[]{9,(byte)255,0,0,1},0,5) || size < 10 || size > 8192)
            throw new IOException("invalid Bluetooth frame");
        byte[] body = new byte[size-10];
        input.readFully(body);
        int sum = 0;
        for (byte b : header) sum += b;
        for (byte b : body) sum += b;
        if ((sum & 255) != input.readUnsignedByte()) throw new IOException("invalid Bluetooth checksum");
        if (header[5] != 1 || header[6] != 1) return null;
        Soundcore s = new Soundcore();
        for (int i=0; i<body.length;) {
            if (i+2 > body.length) throw new IOException("incomplete tag");
            int tag=body[i++] & 255, length=body[i++] & 255;
            if (i+length > body.length) throw new IOException("incomplete field");
            if (length == 5 && (tag == 5 || tag == 6 || tag == 9)) {
                String version = new String(body,i,length,StandardCharsets.US_ASCII);
                if (tag == 5) s.left = version;
                if (tag == 6) s.right = version;
                if (tag == 9) s.box = version;
            }
            if (tag == 27 && length >= 2) s.easyChat = body[i+1] & 0x40;
            if (tag == 36 && length >= 2 && (body[i] & 255) <= 3) s.mode = body[i];
            i += length;
        }
        return s;
    }

    static final class Changes {
        int previous = -1;
        long timestamp;
        boolean receive(Soundcore s, long now) {
            boolean changed = s.ready() && previous >= 0 && previous != s.mode && now-timestamp < 2500;
            previous = s.ready() ? s.mode : -1;
            timestamp = now;
            return changed;
        }
    }
}
