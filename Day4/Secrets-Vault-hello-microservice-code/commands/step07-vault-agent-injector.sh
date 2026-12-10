# Secrets and Vault lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# No Kubernetes Secret this time. A sidecar logs in to Vault and writes application.properties into the pod. Create hello-agent, run it as hello-vault, point Spring Boot at /vault/secrets/ and add the agent annotations
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc create deployment hello-agent \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-agent --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set serviceaccount deploy/hello-agent hello-vault
oc set env deploy/hello-agent SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/vault/secrets/
oc patch deploy/hello-agent --patch-file=hello-agent-patch.yaml
oc rollout status deploy/hello-agent
oc exec deploy/hello-agent -c hello-microservice -- curl -s localhost:8080/secret; echo

# Look inside the pod
oc get pods -l app=hello-agent
oc exec deploy/hello-agent -c hello-microservice -- cat /vault/secrets/application.properties
