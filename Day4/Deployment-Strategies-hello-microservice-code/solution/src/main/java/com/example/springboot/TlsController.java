package com.example.springboot;

import java.security.KeyStore;
import java.security.cert.X509Certificate;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;

import jakarta.servlet.http.HttpServletRequest;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ssl.SslBundles;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class TlsController {

    private final SslBundles sslBundles;
    private final String serverBundle;

    public TlsController(SslBundles sslBundles,
                         @Value("${server.ssl.bundle:}") String serverBundle) {
        this.sslBundles = sslBundles;
        this.serverBundle = serverBundle;
    }

    // What this connection looks like from the server side
    @GetMapping("/tls")
    public Map<String, Object> tls(HttpServletRequest request) throws Exception {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("secure", request.isSecure());
        out.put("protocol",
                request.getAttribute("org.apache.tomcat.util.net.secure_protocol_version"));
        out.put("clientCertificate", clientCertificate(request));
        out.put("serverCertificate", serverCertificate());
        return out;
    }

    private static Map<String, Object> clientCertificate(HttpServletRequest request) {
        X509Certificate[] chain = (X509Certificate[])
                request.getAttribute("jakarta.servlet.request.X509Certificate");
        return (chain == null || chain.length == 0) ? null : describe(chain[0]);
    }

    // Reads the bundle every time, so a reloaded certificate shows up at once
    private Map<String, Object> serverCertificate() throws Exception {
        if (serverBundle.isBlank()) {
            return null;
        }
        KeyStore ks = sslBundles.getBundle(serverBundle).getStores().getKeyStore();
        String alias = Collections.list(ks.aliases()).get(0);
        return describe((X509Certificate) ks.getCertificate(alias));
    }

    private static Map<String, Object> describe(X509Certificate cert) {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("subject", cert.getSubjectX500Principal().getName());
        out.put("issuer", cert.getIssuerX500Principal().getName());
        out.put("serial", cert.getSerialNumber().toString(16));
        out.put("notAfter", cert.getNotAfter().toInstant().toString());
        return out;
    }
}
