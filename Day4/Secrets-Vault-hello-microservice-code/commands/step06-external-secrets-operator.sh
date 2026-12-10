# Secrets and Vault lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# ADMIN Install the operator from OperatorHub: Operators > OperatorHub, search External Secrets Operator for Red Hat OpenShift, channel stable-v1, default namespace external-secrets-operator. Or from the CLI:
oc create namespace external-secrets-operator
oc apply -f - <<'EOF'
apiVersion: operators.coreos.com/v1
kind: OperatorGroup
metadata:
  name: external-secrets-operator
  namespace: external-secrets-operator
spec: {}
---
apiVersion: operators.coreos.com/v1alpha1
kind: Subscription
metadata:
  name: openshift-external-secrets-operator
  namespace: external-secrets-operator
spec:
  channel: stable-v1
  name: openshift-external-secrets-operator
  source: redhat-operators
  sourceNamespace: openshift-marketplace
  installPlanApproval: Automatic
EOF
oc -n external-secrets-operator get csv -w

# ADMIN The operator only deploys ESO itself once you create the ExternalSecretsConfig named cluster. The operator puts NetworkPolicies in place that deny all egress from ESO by default, so this one also opens port 8200 toward Vault:
oc apply -f - <<'EOF'
apiVersion: operator.openshift.io/v1alpha1
kind: ExternalSecretsConfig
metadata:
  name: cluster
spec:
  controllerConfig:
    networkPolicies:
    - name: allow-egress-to-vault
      componentName: ExternalSecretsCoreController
      egress:
      - ports:
        - port: 8200
          protocol: TCP
EOF
oc -n external-secrets get pods
oc get crd | grep external-secrets.io

# Back as a student. Create the SecretStore. ESO logs in to Vault with a token it requests for hello-vault, the service account your Vault role already trusts:
oc apply -f - <<EOF
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: vault
spec:
  provider:
    vault:
      server: http://vault.vault.svc:8200
      path: secret
      version: v2
      auth:
        kubernetes:
          mountPath: kubernetes
          role: jegan-hello
          serviceAccountRef:
            name: hello-vault
EOF
oc get secretstore vault

# Create the ExternalSecret. It maps each Vault field to a key of a new Secret hello-db-eso and re-reads Vault every 30 seconds:
oc apply -f - <<EOF
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: hello-db-eso
spec:
  refreshInterval: 30s
  secretStoreRef:
    name: vault
    kind: SecretStore
  target:
    name: hello-db-eso
    creationPolicy: Owner
  data:
  - secretKey: username
    remoteRef:
      key: jegan/hello
      property: username
  - secretKey: password
    remoteRef:
      key: jegan/hello
      property: password
EOF
oc get externalsecret hello-db-eso
oc extract secret/hello-db-eso --to=-

# Deploy hello-eso and mount the synced Secret exactly as in Step 3:
mkapp hello-eso
oc set volume deploy/hello-eso --add --name=db --type=secret \
    --secret-name=hello-db-eso --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-eso
show hello-eso
