# Distributed Tracing lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time.

cd ~/openshift-dec-2026/Day5/Distributed-Tracing-hello-microservice-code
cat openshift/hello-otel-collector.yaml
oc apply -f openshift/hello-otel-collector.yaml
sleep 5
oc rollout status deploy/hello-collector
oc get otelcol
oc get pods,svc -l app.kubernetes.io/component=opentelemetry-collector

CURL_TRACE=$(openssl rand -hex 16)
END=$(date +%s%N)
sed -e "s/TRACE_ID/$CURL_TRACE/" -e "s/SPAN_ID/$(openssl rand -hex 8)/" \
    -e "s/START/$((END - 250000000))/" -e "s/END/$END/" payloads/span.json > /tmp/span.json
echo $CURL_TRACE
grep -E 'traceId|hello-from' /tmp/span.json
oc exec -i deploy/hello-frontend -- curl -s http://hello-collector:4318/v1/traces \
    -H 'Content-Type: application/json' --data-binary @- < /tmp/span.json
sleep 2
oc logs deploy/hello-collector | grep -B10 -A5 'hello-from-curl'
