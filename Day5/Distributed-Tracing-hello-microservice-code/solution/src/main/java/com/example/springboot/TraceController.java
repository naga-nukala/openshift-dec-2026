package com.example.springboot;

import java.util.concurrent.ThreadLocalRandom;

import io.micrometer.observation.Observation;
import io.micrometer.observation.ObservationRegistry;
import io.micrometer.tracing.Span;
import io.micrometer.tracing.Tracer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestClient;

// Tracing lab: one request that crosses two services.
//   /checkout?item=book&qty=2   works out a price in its own span "checkout.price",
//                               then calls /order on the next service (hello.tracing.next-url)
// Deploy the same image twice: hello-frontend (next-url = hello-backend) and hello-backend.
// Spring Boot traces the incoming request and the RestClient call by itself, and the
// RestClient sends the trace ID to the next service in the traceparent header.
@RestController
public class TraceController {

    private static final Logger log = LoggerFactory.getLogger(TraceController.class);

    private final RestClient next;
    private final ObservationRegistry registry;
    private final Tracer tracer;

    // RestClient.Builder from Spring Boot: already instrumented for tracing
    public TraceController(RestClient.Builder builder, ObservationRegistry registry, Tracer tracer,
                           @Value("${hello.tracing.next-url:http://localhost:8080}") String nextUrl) {
        this.next = builder.clone().baseUrl(nextUrl).build();
        this.registry = registry;
        this.tracer = tracer;
    }

    @GetMapping("/checkout")
    public String checkout(@RequestParam(defaultValue = "book") String item,
                           @RequestParam(defaultValue = "1") int qty) {
        log.info("Checkout started for {} x {}", qty, item);

        // A span of our own, with two tags: item (few values) and qty (many values)
        double price = Observation.createNotStarted("checkout.price", registry)
                .lowCardinalityKeyValue("item", item)
                .highCardinalityKeyValue("qty", String.valueOf(qty))
                .observe(() -> price(item, qty));

        String order = next.get()
                .uri("/order?item={item}&qty={qty}", item, qty)
                .retrieve()
                .body(String.class);

        Span span = tracer.currentSpan();
        String traceId = span == null ? "none" : span.context().traceId();
        return "Trace " + traceId + "  price " + price + "  " + order;
    }

    private double price(String item, int qty) {
        try {
            Thread.sleep(ThreadLocalRandom.current().nextInt(20, 60));   // a slow price lookup
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        return switch (item) {
            case "pen" -> 2.5 * qty;
            case "mug" -> 8.0 * qty;
            default -> 12.0 * qty;
        };
    }
}
