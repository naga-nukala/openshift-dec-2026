# Logging lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time.

LOKI=https://logging-loki-openshift-logging.apps.ocp4.palmeto.org/api/logs/v1/application
AUTH="Authorization: Bearer $(oc whoami -t)"
curl -sk -H "$AUTH" "$LOKI/loki/api/v1/labels" | jq -r '.data[]'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/label/kubernetes_pod_name/values" \
    --data-urlencode 'query={kubernetes_namespace_name="jegan"}' | jq -r '.data[]'

Q="{kubernetes_namespace_name=\"jegan\", kubernetes_pod_name=\"$POD\"}"
echo "$Q"
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=1h -d limit=1 | jq '.data.result[0].values[0][1] | fromjson'

Q='{kubernetes_namespace_name="jegan"} |= "Large order"'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=10m -d limit=3 | jq -r '.data.result[].values[][1] | fromjson | .message'
Q='{kubernetes_namespace_name="jegan"} | json | level="error"'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=10m -d limit=2 | jq -r '.data.result[].values[][1] | fromjson | .message'

Q='sum by (level) (count_over_time({kubernetes_namespace_name="jegan"} | json [10m]))'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query" --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric.level, .value[1]]'
Q='{kubernetes_namespace_name="elk"}'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -o /dev/null -w '%{http_code}\n'
INFRA=https://logging-loki-openshift-logging.apps.ocp4.palmeto.org/api/logs/v1/infrastructure
curl -sk -H "$AUTH" "$INFRA/loki/api/v1/labels" -o /dev/null -w '%{http_code}\n'
