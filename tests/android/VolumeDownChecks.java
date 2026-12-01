package local.jim.earbudmute;

public final class VolumeDownChecks {
    static void check(boolean ok) { if (!ok) throw new AssertionError("Volume-down detection"); }
    public static void main(String[] args) { run(); System.out.println("Passed volume-down checks."); }
    static void run() {
        VolumeDown d = new VolumeDown();
        check(d.sample(8, 0) == -1);
        check(d.sample(9, 120) == -1); // Slide up.
        check(d.sample(8, 240) == 9);
        check(d.sample(8, 360) == -1);
        check(d.sample(9, 480) == -1); // Restored level.
        check(d.sample(8, 600) == -1); // Delayed echo.
        check(d.sample(9, 720) == -1);
        check(d.sample(8, 1200) == 9); // Next deliberate down-slide.
        check(d.sample(4, 3400) == -1); // Gap.
        d.reset();
        check(d.sample(2, 3450) == -1); // New route.
        check(d.sample(2, 3570) == -1); // ANC changes leave volume constant.

        CallEntry entry = new CallEntry();
        entry.observe(true, 0);  // Restart in an existing call.
        check(!entry.takeForLiberty(10));
        entry.observe(false, 100);
        entry.observe(true, 240); // Brief audio mode dropout.
        check(!entry.takeForLiberty(500));
        entry.observe(false, 1000);
        entry.observe(true, 2500);
        entry.observe(true, 3200);
        check(entry.takeForLiberty(3400)); // Route ready after call started.
        entry.observe(true, 6000);
        check(!entry.takeForLiberty(6000)); // Route reconnect, polling gap or later mute.
        entry.observe(false, 7000);
        entry.observe(true, 9000);
        check(!entry.takeForLiberty(15000)); // Headset selected late in an existing call.
        entry.observe(false, 16000);
        entry.observe(true, 18500);
        check(entry.takeForLiberty(18500)); // Next genuine call.
        entry = new CallEntry();
        entry.observe(false, 0);
        entry.observe(true, 200);
        check(entry.takeForLiberty(200));
    }
}
