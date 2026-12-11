# Grafana lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time.

oc apply -f openshift/hello-folder.yaml
oc apply -f openshift/hello-dashboard.yaml
sleep 20
oc get grafanafolder,grafanadashboard
oc get grafanadashboard hello-microservice -o jsonpath='{.spec.json}' \
    | jq -r '.templating.list[].name, (.panels[] | "\(.type)\t\(.title)")'

diff openshift/hello-dashboard.yaml openshift/hello-dashboard-v2.yaml | grep '"title"'
oc apply -f openshift/hello-dashboard-v2.yaml
sleep 40
curl -sk -u "admin:$PASS" "$GRAFANA/api/dashboards/uid/hello-microservice" \
    | jq -r '.meta.folderTitle, .dashboard.panels[].title'

kill %1
