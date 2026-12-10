# Certificates and TLS lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# HTTPS: hello-client calls hello-server with the bundle ca-trust, which trusts the CA in /etc/tls/ca
oc create deployment hello-client \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-client --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-client --add --type=configmap --configmap-name=lab-ca \
    --mount-path=/etc/tls/ca
oc set env deploy/hello-client SPRING_PROFILES_ACTIVE=client \
    HELLO_DOWNSTREAM_URL=https://hello-server:8443/tls HELLO_DOWNSTREAM_SSL_BUNDLE=ca-trust
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, error}'

# mTLS: make a client certificate for hello-client
cd ~/tls-lab
openssl req -newkey rsa:2048 -nodes -keyout client.key -out client.csr -subj "/CN=hello-client"
openssl x509 -req -in client.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 \
    -out client.crt
oc create secret tls hello-client-cert --cert=client.crt --key=client.key

# The mtls profile makes hello-server demand a client certificate. The bundle mtls-client sends hello-client's certificate
oc set volume deploy/hello-server --add --type=configmap --configmap-name=lab-ca \
    --mount-path=/etc/tls/ca
oc set env deploy/hello-server SPRING_PROFILES_ACTIVE=tls,mtls
oc rollout status deploy/hello-server

oc set volume deploy/hello-client --add --type=secret --secret-name=hello-client-cert \
    --mount-path=/etc/tls/client
oc set env deploy/hello-client SPRING_PROFILES_ACTIVE=client,client-cert \
    HELLO_DOWNSTREAM_SSL_BUNDLE=mtls-client
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, client: .response.clientCertificate.subject}'
