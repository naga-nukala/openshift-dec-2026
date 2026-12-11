package com.example.springboot;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "hello")
public class HelloProperties {

    private String message = "Hello Microservice 1.0 !";
    private String environment = "local";

    public String getMessage() { return message; }
    public void setMessage(String message) { this.message = message; }

    public String getEnvironment() { return environment; }
    public void setEnvironment(String environment) { this.environment = environment; }
}
