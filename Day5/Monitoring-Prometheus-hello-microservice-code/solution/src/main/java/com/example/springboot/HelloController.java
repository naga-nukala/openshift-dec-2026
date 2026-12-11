package com.example.springboot;

import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.PropertySource;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {

    private final HelloProperties hello;
    private final ConfigurableEnvironment env;

    public HelloController(HelloProperties hello, ConfigurableEnvironment env) {
        this.hello = hello;
        this.env = env;
    }

    @GetMapping("/")
    public String index() {
        return hello.getMessage();
    }

    @GetMapping("/config")
    public Map<String, Object> config() {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("message", hello.getMessage());
        out.put("environment", hello.getEnvironment());
        out.put("activeProfiles", Arrays.asList(env.getActiveProfiles()));
        out.put("messageSource", sourceOf("hello.message"));
        return out;
    }

    private String sourceOf(String key) {
        for (PropertySource<?> ps : env.getPropertySources()) {
            if (!"configurationProperties".equals(ps.getName()) && ps.containsProperty(key)) {
                return ps.getName();
            }
        }
        return "default in HelloProperties.java";
    }
}
