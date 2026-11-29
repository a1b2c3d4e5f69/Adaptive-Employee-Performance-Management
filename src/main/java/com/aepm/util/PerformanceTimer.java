package com.aepm.util;

public final class PerformanceTimer {

    private PerformanceTimer() {
    }

    public static long start() {
        return System.nanoTime();
    }

    public static double stopMillis(
            String operation,
            long startTime
    ) {

        double elapsedMs =
                (System.nanoTime() - startTime)
                        / 1_000_000.0;

        System.out.printf(
                "[PERFORMANCE] %s: %.2f ms%n",
                operation,
                elapsedMs
        );

        return elapsedMs;
    }
}