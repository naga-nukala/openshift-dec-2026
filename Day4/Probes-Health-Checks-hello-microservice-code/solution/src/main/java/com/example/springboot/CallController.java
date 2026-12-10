package com.example.springboot;

import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.json.JsonParserFactory;
import org.springframework.boot.restclient.autoconfigure.RestClientSsl;
import org.springframework.boot.ssl.SslBundles;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestClient;

@RestController
public class CallController {

    private final RestClient.Builder builder;
    private final RestClientSsl ssl;
    private final String url;
    private final String bundle;
    private volatile RestClient client;

    public CallController(RestClient.Builder builder, RestClientSsl ssl, SslBundles sslBundles,
                          @Value("${hello.downstream.url:https://localhost:8443/tls}")
                          String url,
                          @Value("${hello.downstream.ssl-bundle:}") String bundle) {
        this.builder = builder;
        this.ssl = ssl;
        this.url = url;
        this.bundle = bundle;
        this.client = build();
        if (!bundle.isBlank()) {
            // Rebuild the client when the bundle's files change on disk
            sslBundles.addBundleUpdateHandler(bundle, updated -> this.client = build());
        }
    }

    private RestClient build() {
        RestClient.Builder b = builder.clone();
        return bundle.isBlank() ? b.build() : b.apply(ssl.fromBundle(bundle)).build();
    }

    // Calls the downstream service and reports what happened
    @GetMapping("/call")
    public Map<String, Object> call() {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("url", url);
        out.put("sslBundle", bundle.isBlank() ? "none (JVM default trust store)" : bundle);
        try {
            ResponseEntity<String> res =
                    client.get().uri(url).retrieve().toEntity(String.class);
            String body = res.getBody() == null ? "" : res.getBody().replaceAll("\\s+", " ");
            out.put("status", res.getStatusCode().value());
            // JSON from another hello-microservice is shown as JSON,
            // anything else as its first 60 characters
            out.put("response", body.startsWith("{")
                    ? JsonParserFactory.getJsonParser().parseMap(body)
                    : body.substring(0, Math.min(60, body.length())));
        } catch (Exception e) {
            Throwable root = e;
            while (root.getCause() != null) {
                root = root.getCause();
            }
            out.put("error", root.getClass().getSimpleName() + ": " + root.getMessage());
        }
        return out;
    }
}
