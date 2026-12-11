package com.example.springboot;

import java.net.InetAddress;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

// Deployment Strategies lab: prints the app version and the pod that answered.
// Step 0 builds this file twice: once as v1, then with VERSION changed to "v2".
@RestController
public class VersionController {

    private static final String VERSION = "v1";

    @GetMapping("/version")
    public String version() throws Exception {
        return VERSION + " " + InetAddress.getLocalHost().getHostName() + "\n";
    }
}
