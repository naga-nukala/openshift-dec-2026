# Certificates and TLS lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Create a CA Issuer, then ask it for a certificate. cert-manager writes it to the Secret hello-cm-server-tls
cd ~/openshift-dec-2026/Day4/Certificates-TLS-hello-microservice-code/openshift
oc apply -f cert-manager-ca-issuer.yaml
oc wait --for=condition=Ready issuer/lab-ca --timeout=120s
oc apply -f cert-manager-certificates.yaml
oc wait --for=condition=Ready certificate/hello-cm-server --timeout=120s

# Run the app with it. The Secret also holds ca.crt, so the pod can check its own certificate
oc create service clusterip hello-cm --tcp=8443:8443
oc create deployment hello-cm \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-cm --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-cm --add --type=secret --secret-name=hello-cm-server-tls \
    --mount-path=/etc/tls/server
oc set env deploy/hello-cm SPRING_PROFILES_ACTIVE=tls
oc rollout status deploy/hello-cm
oc exec deploy/hello-cm -c hello-microservice -- curl -s --cacert /etc/tls/server/ca.crt \
    https://hello-cm:8443/tls | jq -c .serverCertificate
