# Secrets and Vault lab
# ADMIN: trainer setup and final clean up, cluster-admin only. Trainees skip this file.

# ADMIN: Install HashiCorp Vault with Helm
# ADMIN: Install HashiCorp Vault with Helm
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update
helm install vault hashicorp/vault --version 0.35.0 \
    --namespace vault --create-namespace \
    --set global.openshift=true \
    --set server.dev.enabled=true \
    --set server.dev.devRootToken=root
oc -n vault wait --for=condition=Ready pod/vault-0 --timeout=300s
oc -n vault get pods

# ADMIN: Enable Kubernetes authentication in Vault
# ADMIN: Enable Kubernetes authentication in Vault
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault auth enable kubernetes
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault write auth/kubernetes/config \
    kubernetes_host=https://kubernetes.default.svc:443

# ADMIN: Install the External Secrets Operator
# ADMIN: Install the External Secrets Operator
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc create namespace external-secrets-operator
oc apply -f admin/external-secrets-operator.yaml
until oc -n external-secrets-operator get csv 2>/dev/null | grep -q Succeeded; do sleep 10; done
oc apply -f admin/externalsecretsconfig.yaml
until oc -n external-secrets get deploy external-secrets-webhook >/dev/null 2>&1; do sleep 5; done
oc -n external-secrets wait --for=condition=Available deploy --all --timeout=300s

# ADMIN: Install the Vault Secrets Operator
# --- ADMIN: Install the Vault Secrets Operator ---
# admin/vault-secrets-operator.yaml uses channel stable. If the first command prints another channel, edit the file first
oc get packagemanifest vault-secrets-operator -n openshift-marketplace \
    -o jsonpath='{.status.defaultChannel}{"\n"}'
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f admin/vault-secrets-operator.yaml
until oc -n openshift-operators get csv 2>/dev/null | grep vault | grep -q Succeeded; do sleep 10; done
oc get crd vaultstaticsecrets.secrets.hashicorp.com

# ADMIN: After the last class, remove the shared pieces
# ADMIN: After the last class, remove the shared pieces
helm uninstall vault -n vault && oc delete project vault
oc delete externalsecretsconfig cluster
oc -n external-secrets-operator delete subscription openshift-external-secrets-operator
oc -n openshift-operators delete subscription vault-secrets-operator
oc get csv -A | grep -Ei 'external-secrets|vault'
