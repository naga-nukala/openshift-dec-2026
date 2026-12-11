# Monitoring with Prometheus lab
# Commands for ADMIN: Enable monitoring for user-defined projects, copied from the lab handout.
# Paste them one block at a time.

# OpenShift ships two Prometheus stacks. The platform one (openshift-monitoring) is always on and scrapes the cluster. The user workload one scrapes your apps. It is off until this ConfigMap turns it on
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Monitoring-Prometheus-hello-microservice-code/openshift
oc -n openshift-monitoring get configmap cluster-monitoring-config -o yaml
oc create -f admin/cluster-monitoring-config.yaml
until oc -n openshift-user-workload-monitoring get pod prometheus-user-workload-0 >/dev/null 2>&1; do
    sleep 10; done
oc -n openshift-user-workload-monitoring wait --for=condition=Ready pod --all --timeout=300s
oc -n openshift-user-workload-monitoring get pods
