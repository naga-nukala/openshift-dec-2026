# Secrets and Vault lab
# Commands for Step 10, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Step 10: Clean up
oc exec vault-cli -- vault kv metadata delete secret/jegan/hello
oc exec vault-cli -- vault delete auth/kubernetes/role/jegan-hello
oc exec vault-cli -- vault policy delete jegan-hello-read
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
