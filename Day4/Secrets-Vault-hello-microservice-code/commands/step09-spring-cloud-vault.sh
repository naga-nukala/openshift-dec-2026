# Secrets and Vault lab
# Commands for Step 9, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Create hello-scv with the hello-vault service account and switch Spring Cloud Vault on with environment variables. None of these values is secret:
mkapp hello-scv
oc rollout pause deploy/hello-scv
oc set serviceaccount deploy/hello-scv hello-vault
oc set env deploy/hello-scv \
    SPRING_CLOUD_VAULT_ENABLED=true \
    SPRING_CLOUD_VAULT_URI=http://vault.vault.svc:8200 \
    SPRING_CLOUD_VAULT_AUTHENTICATION=KUBERNETES \
    SPRING_CLOUD_VAULT_KUBERNETES_ROLE=jegan-hello \
    SPRING_CLOUD_VAULT_FAIL_FAST=true \
    SPRING_CONFIG_IMPORT=vault://secret/jegan/hello \
    'DB_USERNAME=${username}' 'DB_PASSWORD=${password}'
oc rollout resume deploy/hello-scv
oc rollout status deploy/hello-scv
show hello-scv
oc logs deploy/hello-scv | grep -iE 'vault|Started'
