package com.example.springboot;

import java.net.InetAddress;
import java.time.Duration;
import java.time.Instant;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

// A request that takes a while: used to see graceful shutdown let it finish
@RestController
public class SlowController {

    @GetMapping("/slow")
    public String slow(@RequestParam(defaultValue = "10") int seconds) throws Exception {
        Instant start = Instant.now();
        DownstreamHealthIndicator.sleep(Duration.ofSeconds(seconds));
        return "Finished " + seconds + " s request on "
                + InetAddress.getLocalHost().getHostName()
                + ", started " + start + "\n";
    }
}
