# Distributed Tracing lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Distributed-Tracing-hello-microservice-code/openshift
oc get packagemanifest -n openshift-marketplace opentelemetry-product tempo-product
oc apply -f admin/tracing-operators.yaml
for ns in openshift-opentelemetry-operator openshift-tempo-operator; do
    until oc -n $ns get csv -o name 2>/dev/null | grep -q .; do sleep 5; done
    oc -n $ns wait --for=jsonpath='{.status.phase}'=Succeeded csv --all --timeout=600s; done
oc get csv -n openshift-tempo-operator | grep -E 'NAME|opentelemetry|tempo|observability'
