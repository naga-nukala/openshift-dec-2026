# Alerts lab
# Commands for ADMIN: Enable Alertmanager for user-defined projects, copied from the lab handout.
# Paste them one block at a time.

oc -n openshift-user-workload-monitoring get configmap user-workload-monitoring-config -o yaml
oc create -f admin/user-workload-monitoring-config.yaml
UWM=openshift-user-workload-monitoring
until oc -n $UWM get pod alertmanager-user-workload-0 >/dev/null 2>&1; do sleep 10; done
oc -n $UWM wait --for=condition=Ready pod --all --timeout=300s
oc -n $UWM get pods -l app.kubernetes.io/name=alertmanager
