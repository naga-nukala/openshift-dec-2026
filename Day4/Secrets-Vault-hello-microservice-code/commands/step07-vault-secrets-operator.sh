# Secrets and Vault lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# ADMIN Install the certified operator: Operators > OperatorHub, search Vault Secrets Operator, install mode All namespaces, namespace openshift-operators. Or from the CLI, after checking the channel name the catalog offers:
oc get packagemanifest vault-secrets-operator -n openshift-marketplace \
    -o jsonpath='{.status.defaultChannel}{"\n"}'
oc apply -f - <<'EOF'
apiVersion: operators.coreos.com/v1alpha1
kind: Subscription
metadata:
  name: vault-secrets-operator
  namespace: openshift-operators
spec:
  channel: stable              # use the default channel printed above
  name: vault-secrets-operator
  source: certified-operators
  sourceNamespace: openshift-marketplace
EOF
oc -n openshift-operators get csv | grep -i vault
oc get crd | grep secrets.hashicorp.com

# Back as a student. Create the connection and the auth object. They reuse the Vault role and service account from Step 5:
oc apply -f - <<EOF
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultConnection
metadata:
  name: vault
spec:
  address: http://vault.vault.svc:8200
---
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultAuth
metadata:
  name: hello-vso
spec:
  vaultConnectionRef: vault
  method: kubernetes
  mount: kubernetes
  kubernetes:
    role: jegan-hello
    serviceAccount: hello-vault
EOF

# Create the Deployment first, then the VaultStaticSecret that feeds it. rolloutRestartTargets tells VSO to restart hello-vso whenever the data changes. The Deployment waits in ContainerCreating until the Secret exists, which takes a few seconds:
mkapp hello-vso
oc set volume deploy/hello-vso --add --name=db --type=secret \
    --secret-name=hello-db-vso --mount-path=/etc/secrets/db --default-mode=0440
oc apply -f - <<EOF
apiVersion: secrets.hashicorp.com/v1beta1
kind: VaultStaticSecret
metadata:
  name: hello-db-vso
spec:
  vaultAuthRef: hello-vso
  mount: secret
  type: kv-v2
  path: jegan/hello
  refreshAfter: 30s
  destination:
    name: hello-db-vso
    create: true
  rolloutRestartTargets:
  - kind: Deployment
    name: hello-vso
EOF
oc rollout status deploy/hello-vso
oc get vaultauth,vaultstaticsecret
oc describe vaultstaticsecret hello-db-vso | tail -4
show hello-vso
