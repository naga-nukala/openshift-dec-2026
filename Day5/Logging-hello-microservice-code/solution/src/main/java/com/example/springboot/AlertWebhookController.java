package com.example.springboot;

import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

// Alerts lab: a webhook receiver for Alertmanager.
// Alertmanager POSTs JSON with a list of alerts. Log one line per alert:
//   ALERT firing HelloUnknownLanguage severity=warning summary=...
@RestController
public class AlertWebhookController {

    private static final Logger log = LoggerFactory.getLogger(AlertWebhookController.class);

    @PostMapping("/alerts")
    @SuppressWarnings("unchecked")
    public String receive(@RequestBody Map<String, Object> body) {
        List<Map<String, Object>> alerts =
                (List<Map<String, Object>>) body.getOrDefault("alerts", List.of());
        for (Map<String, Object> alert : alerts) {
            Map<String, Object> labels =
                    (Map<String, Object>) alert.getOrDefault("labels", Map.of());
            Map<String, Object> annotations =
                    (Map<String, Object>) alert.getOrDefault("annotations", Map.of());
            log.info("ALERT {} {} severity={} summary={}",
                    alert.get("status"), labels.get("alertname"),
                    labels.get("severity"), annotations.get("summary"));
        }
        return "ok\n";
    }
}
