# Monitoring with Prometheus lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time.

# Same query command, different Q. Run each block while the traffic loop runs. A counter only grows, so rate() turns it into per-second speed
Q='sum by (lang) (rate(hello_greetings_total[2m]))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'

# increase() gives the count over a window. sum adds up both pods
Q='sum(increase(hello_greetings_total[5m]))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'

# 95th percentile of /work in seconds: 95 of 100 calls were faster than this
Q='histogram_quantile(0.95, sum by (le) (rate(hello_work_seconds_bucket[2m])))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'

# Requests per second for each URL, from Spring Boot's own http.server.requests metric
Q='sum by (uri) (rate(http_server_requests_seconds_count[2m]))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'

# Heap used per pod in MiB, with a filter on a label
Q='sum by (pod) (jvm_memory_used_bytes{area="heap"}) / 1024 / 1024'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
