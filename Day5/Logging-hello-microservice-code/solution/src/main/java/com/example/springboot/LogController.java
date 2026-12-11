package com.example.springboot;

import java.util.concurrent.atomic.AtomicInteger;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

// Logging lab: log lines worth searching for.
//   /order?item=book&qty=2   INFO  "Order placed" with orderId, item, qty as key-value pairs
//                            WARN  "Large order" as well when qty > 5
//   /fail                    ERROR "Payment failed" with a stack trace
// In plain text the key-value pairs are not printed. With structured logging
// (LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs) they become JSON fields.
@RestController
public class LogController {

    private static final Logger log = LoggerFactory.getLogger(LogController.class);
    private final AtomicInteger orders = new AtomicInteger(1000);

    @GetMapping("/order")
    public String order(@RequestParam(defaultValue = "book") String item,
                        @RequestParam(defaultValue = "1") int qty) {
        String orderId = "ord-" + orders.incrementAndGet();
        log.atInfo()
                .addKeyValue("orderId", orderId)
                .addKeyValue("item", item)
                .addKeyValue("qty", qty)
                .log("Order placed");
        if (qty > 5) {
            log.atWarn()
                    .addKeyValue("orderId", orderId)
                    .addKeyValue("qty", qty)
                    .log("Large order");
        }
        return "Order " + orderId + " placed\n";
    }

    @GetMapping("/fail")
    public String fail() {
        try {
            Integer.parseInt("12x");
        } catch (NumberFormatException e) {
            log.atError()
                    .addKeyValue("orderId", "ord-" + orders.get())
                    .setCause(e)
                    .log("Payment failed");
        }
        return "Payment failed, see the log\n";
    }
}
