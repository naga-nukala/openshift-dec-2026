# Alerts lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time.

cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
cat openshift/hello-alerts.yaml
oc apply -f openshift/hello-alerts.yaml
oc get prometheusrule

AUTH="Authorization: Bearer $(oc whoami -t)"
RULES=https://thanos-querier.openshift-monitoring.svc:9093/api/v1
sleep 30
oc exec deploy/hello-microservice -- curl -sk -G "$RULES/rules" -H "$AUTH" -d namespace=jegan \
    | jq -c '.data.groups[].rules[] | [.name, .health, .state]'
