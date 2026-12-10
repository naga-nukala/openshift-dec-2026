# Certificates and TLS lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# The tls profile serves HTTPS on 8443 with the SSL bundle "server", which reads /etc/tls/server/tls.crt and tls.key
oc create deployment hello-server \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-server --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-server --add --type=secret --secret-name=hello-server-cert \
    --mount-path=/etc/tls/server
oc set env deploy/hello-server SPRING_PROFILES_ACTIVE=tls
oc rollout status deploy/hello-server
oc create service clusterip hello-server --tcp=8443:8443
oc exec deploy/hello-server -c hello-microservice -- curl -sk https://localhost:8443/tls; echo
