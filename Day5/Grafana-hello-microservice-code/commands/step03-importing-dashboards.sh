# Grafana lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time.

cat openshift/jvm-dashboard.yaml
oc apply -f openshift/jvm-dashboard.yaml
sleep 20
oc get grafanadashboard

jq '{title, inputs: [.__inputs[].name], panels: [.panels[].title]}' \
    dashboards/spring-boot-http.json
oc create configmap spring-boot-http --from-file=dashboards/spring-boot-http.json
oc apply -f openshift/http-dashboard.yaml
sleep 20
oc get grafanadashboard
curl -sk -u "admin:$PASS" "$GRAFANA/api/search?type=dash-db" | jq -r '.[].title'
