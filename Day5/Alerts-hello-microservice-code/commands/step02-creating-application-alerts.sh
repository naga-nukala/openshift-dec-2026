# Alerts lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time.

URL=http://hello-microservice-jegan.apps.ocp4.palmeto.org
for i in $(seq 600); do curl -s "$URL/greet?lang=de"; sleep 1; done > /dev/null &
sleep 45
oc exec deploy/hello-microservice -- curl -sk -G "$RULES/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.data.alerts[] | [.labels.alertname, .state, .value]'

sleep 90
oc exec deploy/hello-microservice -- curl -sk -G "$RULES/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.data.alerts[] | [.labels.alertname, .state, .annotations.summary]'
