# Secrets and Vault lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# The app logs in to Vault itself. Create hello-scv, run it as hello-vault and switch Spring Cloud Vault on. None of these values is secret
oc create deployment hello-scv \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-scv --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set serviceaccount deploy/hello-scv hello-vault
oc set env deploy/hello-scv \
    SPRING_CLOUD_VAULT_ENABLED=true \
    SPRING_CLOUD_VAULT_URI=http://vault.vault.svc:8200 \
    SPRING_CLOUD_VAULT_AUTHENTICATION=KUBERNETES \
    SPRING_CLOUD_VAULT_KUBERNETES_ROLE=jegan-hello \
    SPRING_CLOUD_VAULT_FAIL_FAST=true \
    SPRING_CONFIG_IMPORT=vault://secret/jegan/hello \
    'DB_USERNAME=${username}' 'DB_PASSWORD=${password}'
oc rollout status deploy/hello-scv
oc exec deploy/hello-scv -c hello-microservice -- curl -s localhost:8080/secret; echo
