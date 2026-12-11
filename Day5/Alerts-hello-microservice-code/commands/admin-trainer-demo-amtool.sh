# Alerts lab
# Commands for ADMIN: Trainer demo: amtool, copied from the lab handout.
# Paste them one block at a time.

oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
AMPOD="-n openshift-user-workload-monitoring alertmanager-user-workload-0 -c alertmanager"
oc exec $AMPOD -- amtool --alertmanager.url=http://localhost:9093 alert query namespace=jegan
oc exec $AMPOD -- amtool --alertmanager.url=http://localhost:9093 silence query namespace=jegan
oc exec $AMPOD -- amtool --alertmanager.url=http://localhost:9093 config routes
