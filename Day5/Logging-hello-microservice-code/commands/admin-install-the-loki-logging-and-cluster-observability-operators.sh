# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Logging-hello-microservice-code/openshift
oc get packagemanifest -n openshift-marketplace loki-operator cluster-logging \
    cluster-observability-operator
oc apply -f admin/logging-operators.yaml
for ns in openshift-operators-redhat openshift-logging openshift-cluster-observability-operator; do
    until oc -n $ns get csv -o name 2>/dev/null | grep -q .; do sleep 5; done
    oc -n $ns wait --for=jsonpath='{.status.phase}'=Succeeded csv --all --timeout=600s; done
oc get csv -n openshift-logging | grep -E 'NAME|loki|logging|observability'
