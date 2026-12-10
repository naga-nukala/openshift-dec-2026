# Certificates and TLS lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Annotate a Service and OpenShift creates a certificate Secret for it. Wait for the Secret before the Deployment uses it
oc create service clusterip hello-https --tcp=8443:8443
oc annotate service hello-https \
    service.beta.openshift.io/serving-cert-secret-name=hello-https-tls
until oc get secret hello-https-tls >/dev/null 2>&1; do sleep 3; done

oc create deployment hello-https \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-https --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-https --add --type=secret --secret-name=hello-https-tls \
    --mount-path=/etc/tls/server
oc set env deploy/hello-https SPRING_PROFILES_ACTIVE=tls
oc rollout status deploy/hello-https

# Every pod already trusts the service CA through service-ca.crt. No -k needed
oc exec deploy/hello-https -c hello-microservice -- curl -s \
    --cacert /var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt \
    https://hello-https.jegan.svc:8443/tls | jq -c .serverCertificate
