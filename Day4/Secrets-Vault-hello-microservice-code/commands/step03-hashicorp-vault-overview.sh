# Secrets and Vault lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Start a pod with the vault CLI in your project. Every vault command runs inside it with oc exec
oc run vault-cli --image=docker.io/hashicorp/vault:2.2.2 \
    --env=VAULT_ADDR=http://vault.vault.svc:8200 --env=VAULT_TOKEN=root \
    --command -- sleep infinity
oc wait --for=condition=Ready pod/vault-cli --timeout=120s
oc exec vault-cli -- vault status

# Write a secret under your own user name, read it, then change it and read both versions
oc exec vault-cli -- vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v1
oc exec vault-cli -- vault kv get secret/jegan/hello
oc exec vault-cli -- vault kv patch secret/jegan/hello password=Typo-Oops
oc exec vault-cli -- vault kv get -version=1 -field=password secret/jegan/hello; echo
oc exec vault-cli -- vault kv get -version=2 -field=password secret/jegan/hello; echo

# Put version 1 back. It becomes version 3
oc exec vault-cli -- vault kv rollback -version=1 secret/jegan/hello
oc exec vault-cli -- vault kv get -field=password secret/jegan/hello; echo
