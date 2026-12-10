# Certificates and TLS lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Note the serial, then delete the Secret. cert-manager issues a new certificate and Spring Boot reloads it, with no restart
oc exec deploy/hello-cm -c hello-microservice -- curl -sk https://localhost:8443/tls \
    | jq -r .serverCertificate.serial
oc delete secret hello-cm-server-tls
until oc get secret hello-cm-server-tls >/dev/null 2>&1; do sleep 3; done
sleep 120
oc exec deploy/hello-cm -c hello-microservice -- curl -sk https://localhost:8443/tls \
    | jq -r .serverCertificate.serial
oc get pods -l app=hello-cm
