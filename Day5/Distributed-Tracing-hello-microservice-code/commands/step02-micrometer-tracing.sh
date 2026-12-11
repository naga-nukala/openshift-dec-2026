# Distributed Tracing lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time.

cd ~/spring-ms
grep -B3 -A2 'starter-opentelemetry' pom.xml
grep -A12 '^  tracing:' src/main/resources/application.yaml

oc set env deploy/hello-frontend deploy/hello-backend \
    MANAGEMENT_OPENTELEMETRY_TRACING_EXPORT_OTLP_ENDPOINT=http://hello-collector:4318/v1/traces
oc rollout status deploy/hello-backend
oc rollout status deploy/hello-frontend
URL=http://hello-frontend-jegan.apps.ocp4.palmeto.org
curl -s "$URL/checkout?item=book&qty=2"
TRACE=$(curl -s "$URL/checkout?item=mug&qty=3" | awk '{print $2}')
echo $TRACE
oc logs deploy/hello-frontend | grep $TRACE
oc logs deploy/hello-backend | grep $TRACE

sleep 10
oc logs deploy/hello-collector | grep -A4 "Trace ID       : $TRACE" | grep -E 'ID|Name|Kind'

MY_TRACE=$(openssl rand -hex 16)
echo $MY_TRACE
curl -s -H "traceparent: 00-$MY_TRACE-$(openssl rand -hex 8)-01" "$URL/checkout?item=pen&qty=4"

grep -B1 -A4 'createNotStarted' src/main/java/com/example/springboot/TraceController.java
oc exec deploy/hello-frontend -- curl -s localhost:8081/actuator/prometheus \
    | grep '^checkout_price_seconds'
oc logs deploy/hello-collector | grep -A20 'Name           : checkout.price' | grep -E 'item|qty'

for i in $(seq 300); do ITEM=$(shuf -n1 -e book pen mug); QTY=$(shuf -i 1-8 -n1)
    curl -s "$URL/checkout?item=$ITEM&qty=$QTY"; sleep 2; done > /dev/null &
