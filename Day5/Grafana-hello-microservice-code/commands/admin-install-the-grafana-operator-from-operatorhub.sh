# Grafana lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc get packagemanifest grafana-operator -n openshift-marketplace
oc apply -f admin/grafana-operator-subscription.yaml
OPS=openshift-operators
until oc -n $OPS get sub grafana-operator -o jsonpath='{.status.installedCSV}' | grep -q .; do
    sleep 5; done
CSV=$(oc -n $OPS get sub grafana-operator -o jsonpath='{.status.installedCSV}')
oc -n $OPS wait --for=jsonpath='{.status.phase}'=Succeeded csv/$CSV --timeout=300s
oc -n $OPS get pods | grep grafana
oc api-resources --api-group=grafana.integreatly.org | head -8
