package com.example.springboot;

import java.time.Duration;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.InitializingBean;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

// Simulates a slow start: cache loading, schema migration, a large Spring context.
// Runs while the context starts, so no port is open until it is done.
@Component
public class WarmUp implements InitializingBean {

    private static final Logger log = LoggerFactory.getLogger(WarmUp.class);
    private final Duration delay;

    public WarmUp(@Value("${hello.startup.delay:0s}") Duration delay) {
        this.delay = delay;
    }

    @Override
    public void afterPropertiesSet() {
        long total = delay.toSeconds();
        for (long done = 0; done < total; done += 10) {
            log.info("Warming up: {} of {} seconds", done, total);
            DownstreamHealthIndicator.sleep(Duration.ofSeconds(Math.min(10, total - done)));
        }
        if (total > 0) {
            log.info("Warm-up finished after {} seconds", total);
        }
    }
}
