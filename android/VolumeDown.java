package local.jim.earbudmute;

/** Samples one continuous call route. A downward edge returns the level to restore. */
final class VolumeDown {
    private int previous = -1;
    private long lastSample, ignoreUntil;

    void reset() {
        previous = -1;
        lastSample = ignoreUntil = 0;
    }

    int sample(int level, long now) {
        boolean fresh = previous >= 0 && now >= lastSample && now - lastSample <= 1000;
        int restore = fresh && now >= ignoreUntil && level < previous ? previous : -1;
        previous = level;
        lastSample = now;
        if (restore >= 0) ignoreUntil = now + 650; // Let Bluetooth finish the step and its restoration.
        return restore;
    }
}
