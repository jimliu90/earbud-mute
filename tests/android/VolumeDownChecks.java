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
    }
}
