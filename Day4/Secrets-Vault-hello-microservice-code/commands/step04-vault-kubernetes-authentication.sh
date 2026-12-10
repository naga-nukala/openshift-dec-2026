# Secrets and Vault lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A pod logs in to Vault with its service account token. Create the service account, a policy that may only read your secret, and a role that ties them together
oc create serviceaccount hello-vault
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc exec -i vault-cli -- vault policy write jegan-hello-read - < vault/hello-read-policy.hcl
oc exec vault-cli -- vault write auth/kubernetes/role/jegan-hello \
    bound_service_account_names=hello-vault \
    bound_service_account_namespaces=jegan \
    token_policies=jegan-hello-read \
    token_ttl=1h

# Log in as a pod would, with a token for hello-vault, and read the secret with the Vault token you get back
JWT=$(oc create token hello-vault)
VT=$(oc exec vault-cli -- vault write -field=token auth/kubernetes/login role=jegan-hello jwt=$JWT)
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv get -field=username secret/jegan/hello; echo

# The same token may not write, and the default service account may not log in at all
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv put secret/jegan/hello password=hacked
oc exec vault-cli -- vault write auth/kubernetes/login role=jegan-hello \
    jwt=$(oc create token default)
