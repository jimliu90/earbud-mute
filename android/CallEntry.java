package local.jim.earbudmute;

/** Tracks Android call mode separately from Bluetooth route and volume changes. */
final class CallEntry {
    private boolean seenCall;
    private long idleSince = -1, pendingSince = -1;

    void observe(boolean inCall, long now) {
        if (!inCall) {
            if (idleSince < 0) idleSince = now;
            pendingSince = -1;
            return;
        }
        if (idleSince >= 0 && (!seenCall || now - idleSince >= 1000)) pendingSince = now;
        idleSince = -1;
        seenCall = true;
    }

    // Bluetooth can finish routing shortly after Android enters call mode.
    boolean takeForLiberty(long now) {
        long start = pendingSince;
        pendingSince = -1;
        return start >= 0 && now - start <= 5000;
    }
}
