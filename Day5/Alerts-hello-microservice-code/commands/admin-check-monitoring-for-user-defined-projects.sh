# Alerts lab
# Commands for ADMIN: Check monitoring for user-defined projects, copied from the lab handout.
# Paste them one block at a time.

oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code/openshift
oc -n openshift-user-workload-monitoring get pods
oc get clusterrole classroom-monitoring-edit
