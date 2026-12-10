# Secrets and Vault lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# ADMIN Install Vault 2.2.2 with the official Helm chart. global.openshift=true makes the chart leave out the fixed user IDs that the restricted-v2 SCC would reject, and the injector (Step 8) is on by default:
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update
helm install vault hashicorp/vault --version 0.35.0 \
    --namespace vault --create-namespace \
    --set global.openshift=true \
    --set server.dev.enabled=true \
    --set server.dev.devRootToken=root
oc -n vault get pods
oc -n vault get pod vault-0 -o jsonpath='{.metadata.annotations.openshift\.io/scc}'; echo
oc -n vault exec vault-0 -- vault status

# Back as a student. Start a small pod that has the vault CLI, pointed at the Vault service, and wrap it in a shell function so vault works as if it were installed on your workstation:
oc run vault-cli --image=docker.io/hashicorp/vault:2.2.2 \
    --env=VAULT_ADDR=http://vault.vault.svc:8200 --env=VAULT_TOKEN=root \
    --command -- sleep infinity
oc wait --for=condition=Ready pod/vault-cli
vault() { oc exec -i vault-cli -- vault "$@"; }
vault status

# Write your first secret. Everyone writes under their own user name, here secret/jegan/, so nobody overwrites anyone else:
vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v1
vault kv get secret/jegan/hello
vault kv get -field=password secret/jegan/hello; echo

# See versioning. Change the password, read both versions, then put the first value back as version 3:
vault kv patch secret/jegan/hello password=Typo-Oops
vault kv get -version=1 -field=password secret/jegan/hello; echo
vault kv get -version=2 -field=password secret/jegan/hello; echo
vault kv rollback -version=1 secret/jegan/hello
vault kv metadata get secret/jegan/hello | grep -E 'current_version|max_versions'

# See the HTTP call behind a command. Every Vault client, including the Spring library in Step 9, uses this REST API:
vault kv get -output-curl-string secret/jegan/hello
