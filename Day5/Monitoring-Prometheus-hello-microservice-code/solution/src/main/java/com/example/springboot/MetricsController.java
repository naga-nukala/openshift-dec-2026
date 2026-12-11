package com.example.springboot;

import java.time.Duration;
import java.util.Set;
import java.util.concurrent.ThreadLocalRandom;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

// Monitoring lab: two custom metrics.
//   /greet?lang=en|fr|es  counts greetings by language   -> hello_greetings_total{lang="en"}
//   /work                 times 50 to 500 ms of "work"   -> hello_work_seconds_bucket, _count, _sum
@RestController
public class MetricsController {

    private static final Set<String> LANGS = Set.of("en", "fr", "es");

    private final MeterRegistry registry;
    private final Timer workTimer;

    public MetricsController(MeterRegistry registry) {
        this.registry = registry;
        this.workTimer = Timer.builder("hello.work")
                .description("Time spent in /work")
                .publishPercentileHistogram()      // buckets for histogram_quantile()
                .register(registry);
    }

    @GetMapping("/greet")
    public String greet(@RequestParam(defaultValue = "en") String lang) {
        // Keep tag values to a small fixed set: every new value is a new time series
        String tag = LANGS.contains(lang) ? lang : "other";
        Counter.builder("hello.greetings")
                .description("Greetings served, by language")
                .tag("lang", tag)
                .register(registry)
                .increment();
        return switch (tag) {
            case "fr" -> "Bonjour\n";
            case "es" -> "Hola\n";
            default -> "Hello\n";
        };
    }

    @GetMapping("/work")
    public String work() {
        long millis = ThreadLocalRandom.current().nextLong(50, 501);
        workTimer.record(() -> DownstreamHealthIndicator.sleep(Duration.ofMillis(millis)));
        return "Worked " + millis + " ms\n";
    }
}
