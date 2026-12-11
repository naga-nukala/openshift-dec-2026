# Monitoring with Prometheus lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time.

# Your project already has platform metrics: CPU and memory of every container, collected by the kubelet. Ask Thanos Querier for them. Port 9092 answers only for the project you name, with your own token, so you need no extra role
TOKEN=$(oc whoami -t)
THANOS=https://thanos-querier.openshift-monitoring.svc:9092/api/v1/query
oc auth can-i create servicemonitors
Q='sum by (pod) (container_memory_working_set_bytes{container="hello-microservice"})'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'

# Now ask for the metrics the app itself would publish. There are none yet: nothing scrapes the app
Q='up'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
