# Logging lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time.

grep -A4 'atInfo' ~/spring-ms/src/main/java/com/example/springboot/LogController.java
oc logs -l deployment=hello-microservice --tail=20 | grep 'Order placed' | tail -1

oc set env deploy/hello-microservice LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs
oc rollout status deploy/hello-microservice
sleep 20
oc logs -l deployment=hello-microservice --tail=20 | grep '"Large order"' | tail -1 | jq .

curl -s http://hello-microservice-jegan.apps.ocp4.palmeto.org/fail
sleep 2
F='{message, orderId, type: .error.type, lines: (.error.stack_trace | split("\n") | length)}'
oc logs -l deployment=hello-microservice --tail=50 | grep '"Payment failed"' | tail -1 | jq "$F"

SEL='{kubernetes_namespace_name="jegan"} | json msg="message" | line_format "{{.msg}}" | json'
Q="$SEL | qty > 5"
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=5m -d limit=3 | jq -c '.data.result[].stream | {orderId, item, qty, message}'
Q="sum by (item) (count_over_time($SEL | message=\"Order placed\" [5m]))"
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query" --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric.item, .value[1]]'
Q="$SEL | error_type != \"\""
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=5m -d limit=1 | jq -c '.data.result[].stream | {orderId, error_type, log_level}'

QUERY='{"size":2,"sort":[{"@timestamp":"desc"}],"query":{"range":{"structured.qty":{"gt":5}}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.hits.hits[]._source.structured | {orderId, item, qty, message, level: .log.level}'
QUERY='{"size":0,"aggs":{"items":{"terms":{"field":"structured.item.keyword"},'
QUERY+='"aggs":{"qty":{"sum":{"field":"structured.qty"}}}}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.aggregations.items.buckets[] | [.key, .doc_count, .qty.value]'

oc set env deploy/hello-microservice LOGGING_STRUCTURED_FORMAT_CONSOLE=logstash
oc rollout status deploy/hello-microservice
sleep 20
oc logs -l deployment=hello-microservice --tail=20 | grep '"Large order"' | tail -1 | jq .
oc set env deploy/hello-microservice LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs
