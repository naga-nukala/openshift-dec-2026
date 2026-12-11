package com.example.springboot;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.PropertySource;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class SecretController {

    private final DbProperties db;
    private final ConfigurableEnvironment env;

    public SecretController(DbProperties db, ConfigurableEnvironment env) {
        this.db = db;
        this.env = env;
    }

    // Never return a real password. The fingerprint changes when the password changes.
    @GetMapping("/secret")
    public Map<String, Object> secret() {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("username", db.getUsername());
        out.put("passwordFingerprint", fingerprint(db.getPassword()));
        out.put("passwordSource", sourceOf("db.password"));
        return out;
    }

    static String fingerprint(String value) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256")
                    .digest(value.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(hash).substring(0, 8);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private String sourceOf(String key) {
        for (PropertySource<?> ps : env.getPropertySources()) {
            if (!"configurationProperties".equals(ps.getName()) && ps.containsProperty(key)) {
                // DB_PASSWORD=${password} points at another property: follow it
                String raw = String.valueOf(ps.getProperty(key));
                if (raw.startsWith("${") && raw.endsWith("}")) {
                    return ps.getName() + " -> " + sourceOf(raw.substring(2, raw.length() - 1));
                }
                return ps.getName();
            }
        }
        return "default in DbProperties.java";
    }
}
