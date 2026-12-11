# Alerts lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time.

AM=https://alertmanager-user-workload.openshift-user-workload-monitoring.svc:9092/api/v2
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state, .startsAt]'

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
END=$(date -u -d '+30 minutes' +%Y-%m-%dT%H:%M:%SZ)
BODY=$(jq -n --arg s "$NOW" --arg e "$END" '{startsAt: $s, endsAt: $e, createdBy: "jegan",
    comment: "German is coming in release 2", matchers: [{name: "alertname",
    value: "HelloUnknownLanguage", isRegex: false, isEqual: true}]}')
oc exec deploy/hello-microservice -- curl -sk -X POST "$AM/silences?namespace=jegan" \
    -H "$AUTH" -H 'Content-Type: application/json' -d "$BODY"

oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state, .status.silencedBy]'
oc exec deploy/hello-microservice -- curl -sk -G "$AM/silences" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.id, .status.state, .comment, .matchers[].value]'

ID=$(oc exec deploy/hello-microservice -- curl -sk -G "$AM/silences" -H "$AUTH" \
    -d namespace=jegan | jq -r '.[] | select(.status.state == "active") | .id')
oc exec deploy/hello-microservice -- curl -sk -X DELETE "$AM/silence/$ID?namespace=jegan" \
    -H "$AUTH"
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state]'
