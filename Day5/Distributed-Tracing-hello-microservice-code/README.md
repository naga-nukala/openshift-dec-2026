## Lab - Distributed Tracing

Note
<pre>
- Replace jegan with your Linux user everywhere, including the Route host hello-frontend-jegan...
- Lab files: ~/openshift-dec-2026/Day5/Distributed-Tracing-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class.
  Trainees skip them
- The app is the one from the Logging lab plus the OpenTelemetry starter and one class,
  TraceController.java. The same image runs twice, so one request crosses two services:
    hello-frontend  /checkout?item=book&qty=2  works out a price (its own span checkout.price),
                                               then calls /order on hello-backend
    hello-backend   /order                     logs "Order placed" (Logging lab)
- YAML files are in openshift/ (admin/ for the trainer), the hand-made span is in payloads/
</pre>

Topics
<pre>
1. OpenTelemetry Overview  -> your own collector: receivers, processors, exporters; send one span
                              by hand (OTLP is JSON over HTTP)
2. Micrometer Tracing      -> Spring Boot 4 OpenTelemetry starter: one trace across two services,
                              trace and span IDs in the logs, traceparent header, a custom span
3. Tempo Overview          -> the trace store: get a trace by ID, search with TraceQL, Observe >
                              Traces, from a trace ID to the logs in Loki, find the failing hop
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - install the OpenTelemetry and Tempo operators
Two operators from the Red Hat catalog. Red Hat build of OpenTelemetry runs collectors, the Tempo
Operator runs Tempo. The Cluster Observability Operator (for Observe > Traces) is already there
from the Logging lab: the last command checks it
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Distributed-Tracing-hello-microservice-code/openshift
oc get packagemanifest -n openshift-marketplace opentelemetry-product tempo-product
oc apply -f admin/tracing-operators.yaml
for ns in openshift-opentelemetry-operator openshift-tempo-operator; do
    until oc -n $ns get csv -o name 2>/dev/null | grep -q .; do sleep 5; done
    oc -n $ns wait --for=jsonpath='{.status.phase}'=Succeeded csv --all --timeout=600s; done
oc get csv -n openshift-tempo-operator | grep -E 'NAME|opentelemetry|tempo|observability'
```

Expected output
<pre>
NAME                    CATALOG             AGE
opentelemetry-product   Red Hat Operators   12d
tempo-product           Red Hat Operators   12d
namespace/openshift-opentelemetry-operator created
operatorgroup.operators.coreos.com/openshift-opentelemetry-operator created
subscription.operators.coreos.com/opentelemetry-product created
namespace/openshift-tempo-operator created
operatorgroup.operators.coreos.com/openshift-tempo-operator created
subscription.operators.coreos.com/tempo-product created
clusterserviceversion.operators.coreos.com/opentelemetry-operator.v0.1xx.0-1 condition met
clusterserviceversion.operators.coreos.com/tempo-operator.v0.xx.0-1 condition met
NAME                                    DISPLAY                                    ...  PHASE
cluster-observability-operator.v1.4.0   Cluster Observability Operator             ...  Succeeded
opentelemetry-operator.v0.1xx.0-1       Red Hat build of OpenTelemetry             ...  Succeeded
tempo-operator.v0.xx.0-1                Tempo Operator                             ...  Succeeded
</pre>

Note
<pre>
- The same in the web console: Operators > OperatorHub (newer consoles: Ecosystem > Software
  Catalog). Red Hat build of OpenTelemetry and Tempo Operator, both from Red Hat, channel
  stable, the namespaces they suggest. Not the Community OpenTelemetry Operator
- The Day 5 trainer setup may have installed them already: then the CSVs are just listed
- No cluster-observability-operator line: do the first ADMIN step of the Logging lab
- Copied CSVs show up in every namespace, so the last command lists all three from one project
</pre>

#### ADMIN - create Tempo
One Tempo for the class: a TempoMonolithic in project tracing-system. All Tempo components in one
pod, traces on a 10Gi disk, and a gateway that checks the OpenShift token of every reader and
writer. Needs a default StorageClass (see the Logging lab)
```
cat admin/tempo.yaml
oc apply -f admin/tempo.yaml
oc -n tracing-system wait --for=condition=Ready tempomonolithic/classroom --timeout=600s
oc -n tracing-system get tempomonolithic,pods,pvc
oc -n tracing-system get svc tempo-classroom-gateway
```

Expected output
<pre>
...
namespace/tracing-system created
tempomonolithic.tempo.grafana.com/classroom created
tempomonolithic.tempo.grafana.com/classroom condition met
NAME                                             TEMPO VERSION   READY   AGE
tempomonolithic.tempo.grafana.com/classroom      2.10.x          True    2m

NAME                      READY   STATUS    RESTARTS   AGE
pod/tempo-classroom-0     3/3     Running   0          2m

NAME                                                    STATUS   ...  CAPACITY   STORAGECLASS
persistentvolumeclaim/tempo-storage-tempo-classroom-0   Bound    ...  10Gi       lvms-vg1
NAME                      TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)
tempo-classroom-gateway   ClusterIP   172.30.88.14    <none>        8080/TCP,8081/TCP,3200/TCP,...
</pre>

Note
<pre>
- 3/3: tempo, tempo-gateway (checks the token) and tempo-gateway-opa (asks OpenShift what the
  user may see)
- multitenancy mode openshift: needed for Observe > Traces, which lists only Tempo instances
  with tenants. One tenant, dev
- query.rbac: every user may read tenant dev (next steps), but sees the attributes of a span only
  if the user can see the span's project (attribute k8s.namespace.name). Spans of other projects
  show their name and duration, nothing else
- No object storage needed: backend pv keeps the trace blocks on the PVC. For a production size
  use a TempoStack with S3 (the Logging lab's MinIO works, with its own bucket)
- Not Ready: oc -n tracing-system get tempomonolithic classroom -o yaml, read status.conditions.
  Typical: PVC Pending (no default StorageClass)
</pre>

#### ADMIN - the class collector
One OpenTelemetry Collector in tracing-system receives the spans of all trainees and writes them
to Tempo. Only its service account may write into tenant dev
```
oc apply -f admin/otel-central-collector.yaml
oc -n tracing-system rollout status deploy/classroom-collector --timeout=300s
oc -n tracing-system get otelcol
oc -n tracing-system get svc | grep classroom
oc -n tracing-system logs deploy/classroom-collector | grep -i -E 'error|ready'
```

Expected output
<pre>
serviceaccount/otel-classroom created
clusterrole.rbac.authorization.k8s.io/classroom-traces-write created
clusterrolebinding.rbac.authorization.k8s.io/classroom-traces-write created
opentelemetrycollector.opentelemetry.io/classroom created
deployment "classroom-collector" successfully rolled out
NAME        MODE         VERSION   READY   AGE   IMAGE                                    ...
classroom   deployment   0.1xx.0   1/1     40s   registry.redhat.io/rhosdt/opentelemetry-...
classroom-collector              ClusterIP   172.30.41.7    <none>   4317/TCP,4318/TCP   40s
classroom-collector-headless     ClusterIP   None           <none>   4317/TCP,4318/TCP   40s
classroom-collector-monitoring   ClusterIP   172.30.9.211   <none>   8888/TCP            40s
... Everything is ready. Begin running and processing data.
</pre>

Note
<pre>
- Exporter otlp_http goes to the gateway, path /api/traces/v1/dev (dev = tenant), with the
  service account token (bearertokenauth) and the header X-Scope-OrgID: dev
- otlp_grpc and otlp_http are the new names of the otlp and otlphttp exporters (collector 0.144
  and newer). The old names still work but are deprecated
- Later an error like "403 Forbidden" in this log: ClusterRoleBinding classroom-traces-write is
  missing
</pre>

#### ADMIN - Traces in the web console, and what trainees may do
The UIPlugin adds Observe > Traces. tracing-for-trainees.yaml lets project admins create
collectors, lets everyone read traces of tenant dev, and look at (not change) tracing-system
```
oc apply -f admin/tracing-uiplugin.yaml
oc apply -f admin/tracing-for-trainees.yaml
sleep 30
oc get uiplugin distributed-tracing
oc get clusterrole admin -o yaml | grep -B2 -A3 'opentelemetrycollectors$'
```

Expected output
<pre>
uiplugin.observability.openshift.io/distributed-tracing created
clusterrole.rbac.authorization.k8s.io/classroom-otel-collector-edit created
clusterrole.rbac.authorization.k8s.io/classroom-traces-read created
clusterrolebinding.rbac.authorization.k8s.io/classroom-traces-read created
clusterrole.rbac.authorization.k8s.io/classroom-tracing-reader created
rolebinding.rbac.authorization.k8s.io/classroom-tracing-reader created
NAME                  AGE
distributed-tracing   30s
- apiGroups:
  - opentelemetry.io
  resources:
  - opentelemetrycollectors
  verbs:
</pre>

Note
<pre>
- The console shows "Web console update is available": reload the page. Observe > Traces appears
- Neither operator gives project admins rights on its objects. The aggregated role here does it
  for OpenTelemetryCollector only: trainees do not create their own Tempo
- system:authenticated may read tenant dev: fine in class, query RBAC hides other projects'
  attributes. In production bind classroom-traces-read to the teams that need it
</pre>

## Lab steps

#### Prepare - build and deploy the app twice
Fresh clone, then copy in the solution (the Logging lab app plus the OpenTelemetry starter and
TraceController.java)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day5/Distributed-Tracing-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

Build once, deploy the image twice. hello-frontend calls hello-backend, and each one has its own
name (SPRING_APPLICATION_NAME): that name is the service name in every span
```
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-backend \
    -e SPRING_APPLICATION_NAME=hello-backend
oc new-app --image-stream=hello-microservice:latest --name=hello-frontend \
    -e SPRING_APPLICATION_NAME=hello-frontend -e HELLO_TRACING_NEXT_URL=http://hello-backend:8080
oc rollout status deploy/hello-backend
oc rollout status deploy/hello-frontend
oc expose svc/hello-frontend --port=8080
curl -s "http://hello-frontend-jegan.apps.ocp4.palmeto.org/checkout?item=book&qty=2"
```

Expected output
<pre>
...
Push successful
...
deployment "hello-backend" successfully rolled out
deployment "hello-frontend" successfully rolled out
route.route.openshift.io/hello-frontend exposed
Trace 4bf92f3577b34da6a3ce929d0e0e4736  price 24.0  Order ord-1001 placed
</pre>

Note
<pre>
- The answer comes from both services: price from hello-frontend, "Order ord-1001 placed" from
  hello-backend. The trace ID is there already: Spring Boot traces every request, but does not
  send the spans anywhere yet (Step 2)
</pre>

#### 1. OpenTelemetry Overview
OpenTelemetry (OTel) is one open standard for traces, metrics and logs: an API and SDKs for the
code, a wire protocol (OTLP), names for common attributes (semantic conventions), and the
Collector. A trace is one request; each step in it is a span
<pre>
  trace 4bf92f35...  (one request, one trace ID, 32 hex digits)
    span  http get /checkout   hello-frontend   server     ID 5dba715c, no parent
      span  checkout.price     hello-frontend   internal   parent 5dba715c
      span  http get           hello-frontend   client     parent 5dba715c   ID 8d9778a1
        span  http get /order  hello-backend    server     parent 8d9778a1
  Each span: name, start, duration, kind, status, attributes (item=book), and the resource
  attributes of the process that made it (service.name, k8s.namespace.name, k8s.pod.name)

  hello-frontend / hello-backend         your project jegan
     Micrometer Tracing -> OTel SDK
        | OTLP/HTTP :4318
        v
  collector hello (yours)         otlp -> resource processor -> debug + otlp_grpc exporters
        | OTLP/gRPC :4317
        v
  collector classroom             tracing-system, the trainer's
        | OTLP/HTTP + service account token, tenant dev
        v
  Tempo gateway -> Tempo          tracing-system: stores traces, answers queries (Step 3)
        ^
  Observe > Traces, curl with your token
</pre>

Create your collector. The operator turns it into a Deployment and a Service hello-collector
```
cd ~/openshift-dec-2026/Day5/Distributed-Tracing-hello-microservice-code
cat openshift/hello-otel-collector.yaml
oc apply -f openshift/hello-otel-collector.yaml
sleep 5
oc rollout status deploy/hello-collector
oc get otelcol
oc get pods,svc -l app.kubernetes.io/component=opentelemetry-collector
```

Expected output
<pre>
...
opentelemetrycollector.opentelemetry.io/hello created
deployment "hello-collector" successfully rolled out
NAME    MODE         VERSION   READY   AGE   IMAGE                                        ...
hello   deployment   0.1xx.0   1/1     20s   registry.redhat.io/rhosdt/opentelemetry-...
NAME                                   READY   STATUS    RESTARTS   AGE
pod/hello-collector-6d9f8b7c5-q4w2x    1/1     Running   0          20s

NAME                                TYPE        CLUSTER-IP      PORT(S)
service/hello-collector             ClusterIP   172.30.112.40   4317/TCP,4318/TCP
service/hello-collector-headless    ClusterIP   None            4317/TCP,4318/TCP
service/hello-collector-monitoring  ClusterIP   172.30.75.19    8888/TCP
</pre>

OTLP is plain JSON over HTTP. Send one span by hand: a new trace ID (16 random bytes), a span ID
(8 bytes), start and end in nanoseconds. curl runs in the frontend pod, which can reach the
collector's Service
```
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
```

Expected output
<pre>
dd9ac59a294635277b14440d6a7350a1
        "traceId": "dd9ac59a294635277b14440d6a7350a1",
        "name": "hello-from-curl",
{"partialSuccess":{}}
Resource attributes:
     -> service.name: Str(curl-client)
     -> k8s.namespace.name: Str(jegan)
ScopeSpans #0
ScopeSpans SchemaURL:
InstrumentationScope by-hand
Span #0
    Trace ID       : dd9ac59a294635277b14440d6a7350a1
    Parent ID      :
    ID             : e4a94a543270ab06
    Name           : hello-from-curl
    Kind           : Client
    Start time     : 2026-12-11 10:14:08.837014096 +0000 UTC
    End time       : 2026-12-11 10:14:09.087014096 +0000 UTC
    Status code    : Unset
    Status message :
</pre>

Note
<pre>
- {"partialSuccess":{}} means accepted, nothing rejected
- k8s.namespace.name is not in span.json: the resource processor of your collector added it.
  Tempo's query RBAC and the console's Namespace filter use it
- The debug exporter prints every span in the collector's log. The otlp_grpc exporter sent the
  same span on to the class collector, so it is in Tempo now (Step 3 finds it). Keep this
  terminal: $CURL_TRACE is used again
- Why a collector, and not the app straight to Tempo? The app knows one address and no
  password. The collector batches, retries, adds or removes attributes, samples, and can send
  to several back ends. Change the back end, keep the app
- Other receivers: jaeger, zipkin, kafka, prometheus... Other exporters: kafka, zipkin, file...
  The collector speaks to many systems, OTLP inside
</pre>

#### 2. Micrometer Tracing
Spring Boot traces with Micrometer Tracing. The OpenTelemetry bridge turns its spans into OTel
spans, and the OTLP exporter sends them. Spring Boot 4 has one starter for both. Look at the code
and the settings
```
cd ~/spring-ms
grep -B3 -A2 'starter-opentelemetry' pom.xml
grep -A12 '^  tracing:' src/main/resources/application.yaml
```

Expected output
<pre>
    <!-- Tracing lab: Micrometer Tracing with the OpenTelemetry bridge and the OTLP exporter.
         The Spring Boot 4 starter brings micrometer-tracing-bridge-otel,
         opentelemetry-exporter-otlp and the auto-configuration for both -->
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-opentelemetry</artifactId>
    </dependency>
  tracing:
    sampling:
      probability: 1.0          # Tracing lab: trace every request (default 0.1). Classroom only
  opentelemetry:
    resource-attributes:
      k8s.pod.name: ${HOSTNAME:local}   # which pod sent the span (HOSTNAME = pod name)
    # The OTLP endpoint is set per Deployment in the Tracing lab:
    #   MANAGEMENT_OPENTELEMETRY_TRACING_EXPORT_OTLP_ENDPOINT=http://hello-collector:4318/v1/traces
    # Without it no span is sent.
  otlp:
    metrics:
      export:
        enabled: false          # metrics stay on /actuator/prometheus (Monitoring lab)
</pre>

Point both services at your collector. Then one request, and its trace ID in the logs of both
```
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
```

Expected output
<pre>
deployment.apps/hello-frontend updated
deployment.apps/hello-backend updated
deployment "hello-backend" successfully rolled out
deployment "hello-frontend" successfully rolled out
Trace 0af7651916cd43dd8448eb211c80319c  price 24.0  Order ord-1001 placed
9979a26dd388da7c990e5f32feece291
2026-12-11T10:12:17.829Z  INFO 1 --- [hello-frontend] [nio-8080-exec-1] [9979a26dd388da7c990e5f32feece291-5dba715c43c1fefb] com.example.springboot.TraceController   : Checkout started for 3 x mug
2026-12-11T10:12:17.997Z  INFO 1 --- [hello-backend] [nio-8080-exec-1] [9979a26dd388da7c990e5f32feece291-96f28b7a2a3e4feb] com.example.springboot.LogController     : Order placed
</pre>

Note
<pre>
- Every log line written during a request carries [traceId-spanId]. Spring Boot adds it to the
  log pattern as soon as Micrometer Tracing is on the classpath, no code
- Same trace ID in both services, different span IDs: each service made its own span
- With JSON logs (Logging lab, LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs) they are the fields
  traceId and spanId
</pre>

The four spans of that trace, as your collector saw them. Wait 10 seconds first: the app sends
spans in batches every 5 seconds
```
sleep 10
oc logs deploy/hello-collector | grep -A4 "Trace ID       : $TRACE" | grep -E 'ID|Name|Kind'
```

Expected output
<pre>
    Trace ID       : 9979a26dd388da7c990e5f32feece291
    Parent ID      : 5dba715c43c1fefb
    ID             : 2c4e8a1f0b9d7e63
    Name           : checkout.price
    Kind           : Internal
    Trace ID       : 9979a26dd388da7c990e5f32feece291
    Parent ID      :
    ID             : 5dba715c43c1fefb
    Name           : http get /checkout
    Kind           : Server
    Trace ID       : 9979a26dd388da7c990e5f32feece291
    Parent ID      : 5dba715c43c1fefb
    ID             : 8d9778a1827397fe
    Name           : http get
    Kind           : Client
    Trace ID       : 9979a26dd388da7c990e5f32feece291
    Parent ID      : 8d9778a1827397fe
    ID             : 96f28b7a2a3e4feb
    Name           : http get /order
    Kind           : Server
</pre>

Note
<pre>
- http get /checkout: Spring MVC made it (server span, no parent: the trace starts here)
- http get: the RestClient call to hello-backend (client span). The RestClient.Builder from Spring
  Boot is instrumented; RestClient.create() would not be
- http get /order: hello-backend's server span. Its parent is the frontend's client span
- checkout.price: our own span (next part)
</pre>

How does hello-backend know the trace ID? The client sends it in the W3C header traceparent:
00-traceId-parentSpanId-01 (01 = sampled). Send your own and the app continues your trace
```
MY_TRACE=$(openssl rand -hex 16)
echo $MY_TRACE
curl -s -H "traceparent: 00-$MY_TRACE-$(openssl rand -hex 8)-01" "$URL/checkout?item=pen&qty=4"
```

Expected output
<pre>
2d31a132a1d72aecd4bbf421d8b51dce
Trace 2d31a132a1d72aecd4bbf421d8b51dce  price 10.0  Order ord-1004 placed
</pre>

A span of your own: the Observation API. One observation is a timer metric and a span at once.
Low-cardinality tags (few values) go on both, high-cardinality tags (many values) on the span only
```
grep -B1 -A4 'createNotStarted' src/main/java/com/example/springboot/TraceController.java
oc exec deploy/hello-frontend -- curl -s localhost:8081/actuator/prometheus \
    | grep '^checkout_price_seconds'
oc logs deploy/hello-collector | grep -A20 'Name           : checkout.price' | grep -E 'item|qty'
```

Expected output
<pre>
        // A span of our own, with two tags: item (few values) and qty (many values)
        double price = Observation.createNotStarted("checkout.price", registry)
                .lowCardinalityKeyValue("item", item)
                .highCardinalityKeyValue("qty", String.valueOf(qty))
                .observe(() -> price(item, qty));
checkout_price_seconds_count{application="hello-frontend",error="none",item="book"} 1
checkout_price_seconds_sum{application="hello-frontend",error="none",item="book"} 0.042131
checkout_price_seconds_count{application="hello-frontend",error="none",item="mug"} 1
checkout_price_seconds_sum{application="hello-frontend",error="none",item="mug"} 0.024902
checkout_price_seconds_max{application="hello-frontend",error="none",item="book"} 0.042131
checkout_price_seconds_max{application="hello-frontend",error="none",item="mug"} 0.024902
     -> item: Str(book)
     -> qty: Str(2)
     -> item: Str(mug)
     -> qty: Str(3)
</pre>

Send checkouts in the background for about 10 minutes: every 2 seconds, item and qty at random
```
for i in $(seq 300); do ITEM=$(shuf -n1 -e book pen mug); QTY=$(shuf -i 1-8 -n1)
    curl -s "$URL/checkout?item=$ITEM&qty=$QTY"; sleep 2; done > /dev/null &
```

Expected output
<pre>
[1] 52114
</pre>

Note
<pre>
- Keep this terminal open: the loop runs in it. Kill it with kill %1
- management.tracing.sampling.probability: 1.0 traces every request. The default 0.1 keeps one in
  ten. The first service decides, the next ones follow the sampled flag in traceparent
- Without the endpoint setting the app traces but sends nothing (Prepare step). Wrong endpoint:
  the app logs "Failed to export spans"
- Spring Boot 4 property names: management.opentelemetry.tracing.export.otlp.endpoint (spans),
  management.opentelemetry.resource-attributes (attributes on every span),
  management.otlp.metrics.export.enabled (the starter can also send metrics by OTLP; off here)
- @Observed on a method does the same as Observation.createNotStarted(...).observe(...)
</pre>

#### 3. Tempo Overview
Tempo stores traces cheaply: it indexes almost nothing, writes traces in blocks (Parquet) to a
disk or an S3 bucket, and finds them by trace ID or by a TraceQL search
<pre>
  write:  collector --OTLP--> gateway (token: may write tenant dev?) --> distributor
                                 --> ingester (recent traces in memory and a WAL)
                                 --> blocks on the PV (object storage in a TempoStack)
  read:   you --HTTP--> gateway (token: may read tenant dev? which projects may you see?)
                                 --> query frontend --> querier --> ingester + blocks
  compactor: merges blocks, deletes old ones (retention)

  TempoMonolithic = all of it in one pod (classroom). TempoStack = one Deployment or StatefulSet
  per component, S3 storage, sizes 1x.pico and up (production)
</pre>

Look at the class Tempo. You have read access to tracing-system
```
oc -n tracing-system get tempomonolithic,otelcol
oc -n tracing-system get pods
```

Expected output
<pre>
NAME                                           TEMPO VERSION   READY   AGE
tempomonolithic.tempo.grafana.com/classroom    2.10.x          True    1d

NAME                                                  MODE         VERSION   READY   AGE
opentelemetrycollector.opentelemetry.io/classroom     deployment   0.1xx.0   1/1     1d
NAME                                    READY   STATUS    RESTARTS   AGE
classroom-collector-7b9d6c5f8-h2m4k     1/1     Running   0          1d
tempo-classroom-0                       3/3     Running   0          1d
</pre>

Get a trace by ID from the Tempo API, through the gateway, with your own token. curl runs in your
pod (the gateway has no Route). The jq filter lists the spans in start order
```
TEMPO=https://tempo-classroom-gateway.tracing-system.svc:8080/api/traces/v1/dev/tempo/api
AUTH="Authorization: Bearer $(oc whoami -t)"
F='[.trace.resourceSpans[] | (.resource.attributes[] | select(.key=="service.name")
  | .value.stringValue) as $svc | .scopeSpans[].spans[] | {$svc, name, start: .startTimeUnixNano,
  ms: (((.endTimeUnixNano | tonumber) - (.startTimeUnixNano | tonumber)) / 1e6 | floor)}]
  | sort_by(.start)[] | "\(.ms) ms\t\(.svc)\t\(.name)"'
oc exec deploy/hello-frontend -- curl -sk -H "$AUTH" "$TEMPO/v2/traces/$TRACE" | jq -r "$F"
oc exec deploy/hello-frontend -- curl -sk -H "$AUTH" "$TEMPO/v2/traces/$CURL_TRACE" | jq -r "$F"
```

Expected output
<pre>
250 ms	hello-frontend	http get /checkout
24 ms	hello-frontend	checkout.price
153 ms	hello-frontend	http get
50 ms	hello-backend	http get /order
250 ms	curl-client	hello-from-curl
</pre>

Note
<pre>
- One trace, two services. The first request after a restart is slow (250 ms); later ones take
  about 50 ms
- The hand-made span of Step 1 is there too: Tempo does not care who wrote the OTLP
- Path: /api/traces/v1/TENANT/tempo/api/... is the gateway; behind it the normal Tempo API:
  /api/v2/traces/ID, /api/search, /api/search/tags...
- 401: token expired, oc login again and set AUTH again. 403: the trainer's ClusterRoleBinding
  classroom-traces-read is missing
</pre>

Search with TraceQL. { } selects spans by their fields: resource.x (process), span.x (span
attributes), name, duration, status. && and || combine, >> means "has a descendant". Always put
your namespace in: all trainees share tenant dev. A new trace shows up in search about 15 seconds
after its last span (Tempo waits for the trace to finish)
```
NS='resource.k8s.namespace.name = "jegan"'
for q in "{ $NS && resource.service.name = \"hello-backend\" }" \
         "{ $NS && span.item = \"mug\" }" \
         "{ $NS && name = \"checkout.price\" && duration > 50ms }" \
         '{ name = "http get /checkout" } >> { name = "http get /order" }'
do  echo "$q"
    oc exec deploy/hello-frontend -- curl -sk -G -H "$AUTH" "$TEMPO/search" -d limit=3 \
        --data-urlencode "q=$q" | jq -c '.traces[] | [.traceID, .rootTraceName, .durationMs]'
done
```

Expected output
<pre>
{ resource.k8s.namespace.name = "jegan" && resource.service.name = "hello-backend" }
["599938b6951825d80bcc9f5144dc2e08","http get /checkout",40]
["830c59b7ff61caf38304c0ba874bf5c5","http get /checkout",74]
["9979a26dd388da7c990e5f32feece291","http get /checkout",250]
{ resource.k8s.namespace.name = "jegan" && span.item = "mug" }
["c69538a078cc83bd34ebcee9bf4fcc69","http get /checkout",43]
["b4da45fcc017e10d6ab0f9e8370313b","http get /checkout",53]
["9979a26dd388da7c990e5f32feece291","http get /checkout",250]
{ resource.k8s.namespace.name = "jegan" && name = "checkout.price" && duration > 50ms }
["9f740704db45c58277396aa61a8c8587","http get /checkout",61]
["b4da45fcc017e10d6ab0f9e8370313b","http get /checkout",63]
["830c59b7ff61caf38304c0ba874bf5c5","http get /checkout",74]
{ name = "http get /checkout" } >> { name = "http get /order" }
["599938b6951825d80bcc9f5144dc2e08","http get /checkout",40]
["5f3e9d01c2b84a7e9a6d0c13f87b2e45","http get /checkout",47]
["830c59b7ff61caf38304c0ba874bf5c5","http get /checkout",74]
</pre>

Note
<pre>
- NS holds the namespace condition, so each query stays short. Only the last query has no
  namespace
- The last query (>>: a checkout span with an order span below it) has no namespace: it finds
  the traces of every trainee.
  Open one of another project by ID: span names and durations only, no attributes (query RBAC)
- Tempo drops leading zeros of a trace ID in search answers (b4da45fc...313b has 31 digits).
  Get by ID works with or without them
- span.item is the low-cardinality tag of checkout.price. Attributes from Spring: span.method,
  span.status ("200"), span.uri, span.http.url
</pre>

Now in the console: https://console-openshift-console.apps.ocp4.palmeto.org, user jegan
<pre>
1. Observe > Traces. Tempo instance: tracing-system / classroom. Tenant: dev
2. Time range Last 15 minutes. Filter drop-down Namespace > jegan, Service Name > hello-frontend,
   Run query. A scatter plot (duration over time, one dot per trace) and a list of traces
3. Click a trace: the span tree (Gantt chart). hello-backend's span sits under the frontend's
   client span. Click a span: its attributes, the resource attributes (k8s.pod.name...)
4. Show query: the TraceQL the filters built. Replace it with
     { resource.k8s.namespace.name = "jegan" && span.item = "mug" && duration > 50ms }
   and click Run query
5. Filter Span Duration: Min 60ms. Only the slow price lookups are left
</pre>

From a trace to its logs. The trace ID is in every log line, so it is a text search in Loki
(Logging lab). Skip this part if the Logging setup is gone
```
LOKI=https://logging-loki-openshift-logging.apps.ocp4.palmeto.org/api/logs/v1/application
Q="{kubernetes_namespace_name=\"jegan\"} |= \"$TRACE\""
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=1h | jq -r '.data.result[].values[][1] | fromjson | .message'
```

Expected output
<pre>
2026-12-11T10:12:17.997Z  INFO 1 --- [hello-backend] [nio-8080-exec-1] [9979a26dd388da7c990e5f32feece291-96f28b7a2a3e4feb] com.example.springboot.LogController     : Order placed
2026-12-11T10:12:17.829Z  INFO 1 --- [hello-frontend] [nio-8080-exec-1] [9979a26dd388da7c990e5f32feece291-5dba715c43c1fefb] com.example.springboot.TraceController   : Checkout started for 3 x mug
</pre>

Note
<pre>
- The same in the console: Observe > Logs, namespace jegan, Content filter: the trace ID. Both
  pods' lines for that one request
- The other way, log line to trace: copy the trace ID from the log, paste it in Observe > Traces
  (Show query, then just the ID) or use $TEMPO/v2/traces/ID
</pre>

Find the failing hop. Stop hello-backend, send one checkout, and search for spans with an error
```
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
```

Expected output
<pre>
deployment.apps/hello-backend scaled
pod/hello-backend-7c5d9b8f6-x4k2q condition met
{"timestamp":"2026-12-11T10:23:39.227Z","status":500,"error":"Internal Server Error","path":"/checkout"}
53aed4e7e92c1c3536ce54f33e0186e2
["http get","STATUS_CODE_ERROR","I/O error on GET request for \"http://hello-backend:8080/order\": Conne"]
["checkout.price","STATUS_CODE_OK",null]
["http get /checkout","STATUS_CODE_ERROR","I/O error on GET request for \"http://hello-backend:8080/order\": Conne"]
deployment.apps/hello-backend scaled
</pre>

Note
<pre>
- The client span http get failed first (connection refused: no hello-backend pod), then the
  server span http get /checkout with it (500). There is no hello-backend span at all.
  In the console the error spans are red; filter Status > error
- The background loop also failed for those seconds: Observe > Traces shows a row of red dots
- A 4xx answer is not an error in Micrometer's spans: search span.status = "400" for those
</pre>

#### Clean up
```
kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

Note
<pre>
- Your traces stay in Tempo until the compactor deletes them (default retention 14 days, or when
  the trainer removes Tempo)
</pre>

#### ADMIN - clean up after class
Remove the class tracing setup in reverse order. The operators can stay
```
oc delete -f admin/tracing-uiplugin.yaml -f admin/tracing-for-trainees.yaml
oc delete -f admin/otel-central-collector.yaml
oc delete -f admin/tempo.yaml
```

Expected output
<pre>
uiplugin.observability.openshift.io "distributed-tracing" deleted
...
opentelemetrycollector.opentelemetry.io "classroom" deleted
tempomonolithic.tempo.grafana.com "classroom" deleted
namespace "tracing-system" deleted
</pre>
