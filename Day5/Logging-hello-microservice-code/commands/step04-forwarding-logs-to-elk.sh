# Logging lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time.

oc -n openshift-logging get clusterlogforwarder collector \
    -o jsonpath='{.spec.outputs[?(@.name=="elasticsearch")]}' | jq .
ES=http://elasticsearch.elk.svc:9200
oc exec deploy/hello-microservice -- curl -s "$ES/_cat/indices/app-*?v&h=index,docs.count"

QUERY='{"size":3,"sort":[{"@timestamp":"desc"}],"query":{"match_phrase":{"message":"Large order"}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.hits.hits[]._source | [.kubernetes.pod_name, .level, .message[0:40]]'
QUERY='{"size":0,"aggs":{"pods":{"terms":{"field":"kubernetes.pod_name.keyword"}}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.aggregations.pods.buckets[] | [.key, .doc_count]'
