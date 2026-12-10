# Certificates and TLS lab
# ADMIN: trainer setup and final clean up, cluster-admin only. Trainees skip this file.

# ADMIN: Install the cert-manager Operator
# ADMIN: Install the cert-manager Operator
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day4/Certificates-TLS-hello-microservice-code/openshift
oc create namespace cert-manager-operator
oc apply -f admin/cert-manager-operator.yaml
until oc -n cert-manager-operator get csv 2>/dev/null | grep -q Succeeded; do sleep 10; done
until oc -n cert-manager get deploy cert-manager-webhook >/dev/null 2>&1; do sleep 5; done
oc -n cert-manager wait --for=condition=Available deploy --all --timeout=300s

# ADMIN: After the last class, remove cert-manager
# ADMIN: After the last class, remove cert-manager
oc -n cert-manager-operator delete subscription openshift-cert-manager-operator
oc -n cert-manager-operator delete csv \
    -l operators.coreos.com/openshift-cert-manager-operator.cert-manager-operator
oc delete project cert-manager-operator cert-manager
