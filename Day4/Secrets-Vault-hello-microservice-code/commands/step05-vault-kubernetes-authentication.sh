# Secrets and Vault lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# ADMIN Enable the method once. Vault runs inside the cluster, so it can use its own service account to call the TokenReview API; the Helm chart already bound that account to system:auth-delegator:
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault auth enable kubernetes
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault write auth/kubernetes/config \
    kubernetes_host=https://kubernetes.default.svc:443
oc get clusterrolebinding vault-server-binding -o jsonpath='{.roleRef.name}'; echo

# Back as a student. Create the service account your Vault-aware Deployments will use:
oc create serviceaccount hello-vault

# Write a policy that may only read your one secret. Note the data/ in the path:
vault policy write jegan-hello-read - <<EOF
path "secret/data/jegan/hello" {
  capabilities = ["read"]
}
EOF

# Create the role that ties the service account to the policy:
vault write auth/kubernetes/role/jegan-hello \
    bound_service_account_names=hello-vault \
    bound_service_account_namespaces=jegan \
    token_policies=jegan-hello-read \
    token_ttl=1h

# Log in by hand, as a pod would. oc create token issues a JWT for the service account, the same kind of token the kubelet mounts:
JWT=$(oc create token hello-vault)
echo $JWT | jq -R 'split(".")[1] | gsub("-";"+") | gsub("_";"/")
    | @base64d | fromjson | {iss,sub,aud,exp}'
vault write auth/kubernetes/login role=jegan-hello jwt=$JWT

# Use the Vault token you got back. It can read your secret and nothing else:
VT=$(vault write -field=token auth/kubernetes/login role=jegan-hello jwt=$JWT)
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv get -field=username secret/jegan/hello; echo
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv put secret/jegan/hello password=hacked
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv get secret/user99/hello

# Try a service account the role does not name:
vault write auth/kubernetes/login role=jegan-hello jwt=$(oc create token default)
