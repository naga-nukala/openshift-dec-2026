# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

SC=$(oc get storageclass | awk '/(default)/ {print $1}')
echo $SC
sed "s/STORAGECLASS/$SC/" admin/lokistack.yaml | oc apply -f -
oc -n openshift-logging wait --for=condition=Ready lokistack/logging-loki --timeout=600s
oc -n openshift-logging get pods -l app.kubernetes.io/instance=logging-loki
oc -n openshift-logging get pvc
oc -n openshift-logging get route logging-loki
