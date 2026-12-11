# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc -n openshift-logging create sa collector
oc -n openshift-logging adm policy add-cluster-role-to-user collect-application-logs -z collector
oc -n openshift-logging adm policy add-cluster-role-to-user collect-infrastructure-logs \
    -z collector
oc -n openshift-logging adm policy add-cluster-role-to-user logging-collector-logs-writer \
    -z collector
cat admin/clusterlogforwarder.yaml
oc apply -f admin/clusterlogforwarder.yaml
oc -n openshift-logging wait --for=condition=Ready clusterlogforwarder/collector --timeout=300s
oc -n openshift-logging rollout status ds/collector
oc -n openshift-logging get ds collector
