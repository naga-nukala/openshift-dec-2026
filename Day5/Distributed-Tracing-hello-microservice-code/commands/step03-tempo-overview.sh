# Distributed Tracing lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time.

oc -n tracing-system get tempomonolithic,otelcol
oc -n tracing-system get pods

TEMPO=https://tempo-classroom-gateway.tracing-system.svc:8080/api/traces/v1/dev/tempo/api
AUTH="Authorization: Bearer $(oc whoami -t)"
F='[.trace.resourceSpans[] | (.resource.attributes[] | select(.key=="service.name")
  | .value.stringValue) as $svc | .scopeSpans[].spans[] | {$svc, name, start: .startTimeUnixNano,
  ms: (((.endTimeUnixNano | tonumber) - (.startTimeUnixNano | tonumber)) / 1e6 | floor)}]
  | sort_by(.start)[] | "\(.ms) ms\t\(.svc)\t\(.name)"'
oc exec deploy/hello-frontend -- curl -sk -H "$AUTH" "$TEMPO/v2/traces/$TRACE" | jq -r "$F"
oc exec deploy/hello-frontend -- curl -sk -H "$AUTH" "$TEMPO/v2/traces/$CURL_TRACE" | jq -r "$F"

NS='resource.k8s.namespace.name = "jegan"'
for q in "{ $NS && resource.service.name = \"hello-backend\" }" \
         "{ $NS && span.item = \"mug\" }" \
         "{ $NS && name = \"checkout.price\" && duration > 50ms }" \
         '{ name = "http get /checkout" } >> { name = "http get /order" }'
do  echo "$q"
    oc exec deploy/hello-frontend -- curl -sk -G -H "$AUTH" "$TEMPO/search" -d limit=3 \
        --data-urlencode "q=$q" | jq -c '.traces[] | [.traceID, .rootTraceName, .durationMs]'
done

LOKI=https://logging-loki-openshift-logging.apps.ocp4.palmeto.org/api/logs/v1/application
Q="{kubernetes_namespace_name=\"jegan\"} |= \"$TRACE\""
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=1h | jq -r '.data.result[].values[][1] | fromjson | .message'

oc scale deploy/hello-backend --replicas=0
oc wait --for=delete pod -l deployment=hello-backend --timeout=60s
curl -s "$URL/checkout?item=pen&qty=1"; echo
sleep 20
ERR=$(oc exec deploy/hello-frontend -- curl -sk -G -H "$AUTH" "$TEMPO/search" -d limit=1 \
    --data-urlencode "q={ $NS && status = error }" | jq -r '.traces[0].traceID')
echo $ERR
E='.trace.resourceSpans[].scopeSpans[].spans[] | [.name, .status.code, .status.message[0:70]]'
oc exec deploy/hello-frontend -- curl -sk -H "$AUTH" "$TEMPO/v2/traces/$ERR" | jq -c "$E"
oc scale deploy/hello-backend --replicas=1
