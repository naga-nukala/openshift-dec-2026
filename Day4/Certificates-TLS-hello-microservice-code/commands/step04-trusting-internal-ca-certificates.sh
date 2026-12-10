# Certificates and TLS lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Remove the bundle. The JVM then uses its default trust store, which knows public CAs only
oc set env deploy/hello-client HELLO_DOWNSTREAM_SSL_BUNDLE-
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, error}'

# Put the bundle back: its truststore holds the internal CA
oc set env deploy/hello-client HELLO_DOWNSTREAM_SSL_BUNDLE=mtls-client
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, error}'
