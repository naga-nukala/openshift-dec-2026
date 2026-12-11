package com.example.springboot;

import java.net.InetAddress;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.boot.availability.ApplicationAvailability;
import org.springframework.boot.availability.AvailabilityChangeEvent;
import org.springframework.boot.availability.LivenessState;
import org.springframework.boot.availability.ReadinessState;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

// Endpoints that break the app on purpose, so you can watch the probes react.
// Classroom only: never ship these in a real service.
@RestController
@RequestMapping("/probe")
public class ProbeController {

    private final ApplicationEventPublisher events;
    private final ApplicationAvailability availability;
    private final DownstreamHealthIndicator downstream;
    private final Instant started = Instant.now();

    public ProbeController(ApplicationEventPublisher events,
                           ApplicationAvailability availability,
                           DownstreamHealthIndicator downstream) {
        this.events = events;
        this.availability = availability;
        this.downstream = downstream;
    }

    @GetMapping
    public Map<String, Object> status() throws Exception {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("pod", InetAddress.getLocalHost().getHostName());
        out.put("liveness", availability.getLivenessState());
        out.put("readiness", availability.getReadinessState());
        out.put("downstream", downstream.isUp() ? "UP" : "DOWN");
        out.put("downstreamDelayMs", downstream.getDelay().toMillis());
        out.put("uptimeSeconds", Duration.between(started, Instant.now()).toSeconds());
        return out;
    }

    // Liveness DOWN: the kubelet restarts the container
    @PostMapping("/liveness/break")
    public Map<String, Object> breakLiveness() throws Exception {
        AvailabilityChangeEvent.publish(events, this, LivenessState.BROKEN);
        return status();
    }

    // Readiness DOWN: the pod leaves the Service endpoints, nothing restarts
    @PostMapping("/readiness/off")
    public Map<String, Object> readinessOff() throws Exception {
        AvailabilityChangeEvent.publish(events, this, ReadinessState.REFUSING_TRAFFIC);
        return status();
    }

    @PostMapping("/readiness/on")
    public Map<String, Object> readinessOn() throws Exception {
        AvailabilityChangeEvent.publish(events, this, ReadinessState.ACCEPTING_TRAFFIC);
        return status();
    }

    // The simulated dependency: up, down, or slow (?ms=3000)
    @PostMapping("/downstream/{state}")
    public Map<String, Object> downstream(@PathVariable String state,
                                          @RequestParam(defaultValue = "0") long ms)
            throws Exception {
        downstream.setUp(!"down".equals(state));
        downstream.setDelay(Duration.ofMillis("slow".equals(state) ? ms : 0));
        return status();
    }
}
