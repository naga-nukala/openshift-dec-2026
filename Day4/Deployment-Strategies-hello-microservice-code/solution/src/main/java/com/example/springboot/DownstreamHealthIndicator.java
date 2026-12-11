package com.example.springboot;

import java.time.Duration;

import org.springframework.boot.health.contributor.Health;
import org.springframework.boot.health.contributor.HealthIndicator;
import org.springframework.stereotype.Component;

// Pretends to check a service this app depends on. Health id: "downstream".
@Component
public class DownstreamHealthIndicator implements HealthIndicator {

    private volatile boolean up = true;
    private volatile Duration delay = Duration.ZERO;

    @Override
    public Health health() {
        sleep(delay);   // a slow dependency makes the health check slow too
        return (up ? Health.up() : Health.down())
                .withDetail("service", "inventory-api (simulated)")
                .withDetail("delayMs", delay.toMillis())
                .build();
    }

    public void setUp(boolean up) { this.up = up; }
    public boolean isUp() { return up; }
    public void setDelay(Duration delay) { this.delay = delay; }
    public Duration getDelay() { return delay; }

    static void sleep(Duration d) {
        try {
            Thread.sleep(d);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
