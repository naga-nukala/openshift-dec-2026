## Lab - Logging

Note
<pre>
- Replace jegan with your Linux user everywhere, including the Route host hello-microservice-jegan...
- Lab files: ~/openshift-dec-2026/Day5/Logging-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class.
  Trainees skip them
- The app is the one from the Grafana lab plus one new class: LogController.java
  /order?item=book&qty=2  logs INFO "Order placed" (and WARN "Large order" when qty > 5)
  /fail                   logs ERROR "Payment failed" with a stack trace
- YAML files are in openshift/admin/ (trainees only read them)
</pre>

Topics
<pre>
1. OpenShift Logging Overview          -> where logs go: oc logs, Vector, LokiStack, log types
2. Loki and Vector                     -> query Loki with curl and LogQL, logs of a deleted pod
3. Viewing Logs in the Web Console     -> Aggregated Logs tab, Observe > Logs, filters, LogQL
4. Forwarding Logs to ELK              -> the same logs in Elasticsearch, search them in Kibana
5. Structured JSON Logging in Spring Boot -> one setting: ECS JSON, fields you can search on
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - install the Loki, Logging and Cluster Observability operators
Three operators from the Red Hat catalog. Loki Operator runs the log store, Red Hat OpenShift
Logging runs the collector (Vector), Cluster Observability Operator adds Logs to the console
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Logging-hello-microservice-code/openshift
oc get packagemanifest -n openshift-marketplace loki-operator cluster-logging \
    cluster-observability-operator
oc apply -f admin/logging-operators.yaml
for ns in openshift-operators-redhat openshift-logging openshift-cluster-observability-operator; do
    until oc -n $ns get csv -o name 2>/dev/null | grep -q .; do sleep 5; done
    oc -n $ns wait --for=jsonpath='{.status.phase}'=Succeeded csv --all --timeout=600s; done
oc get csv -n openshift-logging | grep -E 'NAME|loki|logging|observability'
```

Expected output
<pre>
NAME                             CATALOG             AGE
cluster-logging                  Red Hat Operators   12d
cluster-observability-operator   Red Hat Operators   12d
loki-operator                    Red Hat Operators   12d
namespace/openshift-operators-redhat created
operatorgroup.operators.coreos.com/loki-operator created
subscription.operators.coreos.com/loki-operator created
namespace/openshift-logging created
operatorgroup.operators.coreos.com/cluster-logging created
subscription.operators.coreos.com/cluster-logging created
namespace/openshift-cluster-observability-operator created
operatorgroup.operators.coreos.com/cluster-observability-operator created
subscription.operators.coreos.com/cluster-observability-operator created
clusterserviceversion.operators.coreos.com/loki-operator.v6.6.1 condition met
clusterserviceversion.operators.coreos.com/cluster-logging.v6.6.1 condition met
clusterserviceversion.operators.coreos.com/cluster-observability-operator.v1.4.0 condition met
NAME                                     DISPLAY                          VERSION   ...  PHASE
cluster-logging.v6.6.1                   Red Hat OpenShift Logging        6.6.1     ...  Succeeded
cluster-observability-operator.v1.4.0    Cluster Observability Operator   1.4.0     ...  Succeeded
loki-operator.v6.6.1                     Loki Operator                    6.6.1     ...  Succeeded
</pre>

Note
<pre>
- The same in the web console: Operators > OperatorHub (newer consoles: Ecosystem > Software
  Catalog). Loki Operator: namespace openshift-operators-redhat. Red Hat OpenShift Logging:
  namespace openshift-logging. Cluster Observability Operator: its suggested namespace
- Choose the Red Hat ones (catalog redhat-operators), not the Community Loki Operator
- Channel stable-6.6 is the newest in December 2026. If the Subscription stays without a CSV,
  check the channel: oc get packagemanifest cluster-logging -n openshift-marketplace
  -o jsonpath='{.status.defaultChannel}' and change it in logging-operators.yaml
- The Loki and Logging operators must have the same version (both 6.6)
- Copied CSVs show up in every namespace, so the last command lists all three from one project
</pre>

#### ADMIN - object storage for Loki
Loki keeps log chunks and its index in an S3 bucket, not on a disk. This cluster is on-prem, so
the bucket comes from inside the cluster. Option A: a small MinIO, one pod and one PVC
```
oc get storageclass
oc apply -f admin/minio.yaml
oc -n minio rollout status deploy/minio --timeout=300s
oc -n minio wait --for=condition=Complete job/create-bucket --timeout=300s
oc -n minio logs job/create-bucket
```

Expected output
<pre>
NAME                 PROVISIONER   RECLAIMPOLICY   VOLUMEBINDINGMODE      ...
lvms-vg1 (default)   topolvm.io    Delete          WaitForFirstConsumer   ...
namespace/minio created
secret/minio-root created
persistentvolumeclaim/minio-data created
deployment.apps/minio created
service/minio created
job.batch/create-bucket created
deployment "minio" successfully rolled out
job.batch/create-bucket condition met
Bucket created successfully `local/loki`.
</pre>

Then tell Loki where the bucket is: a Secret in openshift-logging, with keys the Loki Operator
expects (bucketnames, endpoint, access_key_id, access_key_secret)
```
oc -n openshift-logging create secret generic logging-loki-s3 \
    --from-literal=bucketnames=loki \
    --from-literal=endpoint=http://minio.minio.svc:9000 \
    --from-literal=access_key_id=loki \
    --from-literal=access_key_secret=classroom-loki-2026 \
    --from-literal=region=us-east-1
```

Expected output
<pre>
secret/logging-loki-s3 created
</pre>

Note
<pre>
- One StorageClass must be marked (default). None: oc patch storageclass NAME -p
  '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
- MinIO stopped publishing free images on Docker Hub and quay.io in October 2025. The YAML uses
  Chainguard's free build of it (cgr.dev/chainguard/minio:latest). Classroom only: one pod, no TLS,
  password in a file
- Option B, OpenShift Data Foundation (if the cluster has it): ask for a bucket with an
  ObjectBucketClaim (storageClassName: openshift-storage.noobaa.io) in openshift-logging. ODF
  then creates a ConfigMap (BUCKET_NAME, BUCKET_HOST, BUCKET_PORT) and a Secret
  (AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY) with the claim's name. Put those values into
  logging-loki-s3 instead, endpoint https://BUCKET_HOST:BUCKET_PORT
</pre>


#### ADMIN - create the LokiStack
The Loki Operator turns one LokiStack object into the Loki components (distributor, ingester,
querier, query frontend, compactor, index gateway) and a gateway that checks who may read what.
sed puts the default StorageClass in
```
SC=$(oc get storageclass | awk '/(default)/ {print $1}')
echo $SC
sed "s/STORAGECLASS/$SC/" admin/lokistack.yaml | oc apply -f -
oc -n openshift-logging wait --for=condition=Ready lokistack/logging-loki --timeout=600s
oc -n openshift-logging get pods -l app.kubernetes.io/instance=logging-loki
oc -n openshift-logging get pvc
oc -n openshift-logging get route logging-loki
```

Expected output
<pre>
lvms-vg1
lokistack.loki.grafana.com/logging-loki created
lokistack.loki.grafana.com/logging-loki condition met
NAME                                           READY   STATUS    RESTARTS   AGE
logging-loki-compactor-0                       1/1     Running   0          2m
logging-loki-distributor-6c9f7d8b5-4xk2p       1/1     Running   0          2m
logging-loki-gateway-7b8c9d6f4-m2q8z           2/2     Running   0          2m
logging-loki-gateway-7b8c9d6f4-t5v9c           2/2     Running   0          2m
logging-loki-index-gateway-0                   1/1     Running   0          2m
logging-loki-ingester-0                        1/1     Running   0          2m
logging-loki-querier-5f7b6c9d8-p9w4t           1/1     Running   0          2m
logging-loki-query-frontend-8d6c5b7f9-r7n3k    1/1     Running   0          2m
NAME                                    STATUS   VOLUME     CAPACITY   ACCESS MODES   STORAGECLASS
storage-logging-loki-compactor-0        Bound    pvc-...    10Gi       RWO            lvms-vg1
storage-logging-loki-index-gateway-0    Bound    pvc-...    10Gi       RWO            lvms-vg1
storage-logging-loki-ingester-0         Bound    pvc-...    10Gi       RWO            lvms-vg1
wal-logging-loki-ingester-0             Bound    pvc-...    10Gi       RWO            lvms-vg1
NAME           HOST/PORT                                                 PATH   SERVICES ...
logging-loki   logging-loki-openshift-logging.apps.ocp4.palmeto.org          logging-loki-gateway-...
</pre>

Note
<pre>
- Not Ready after 10 minutes: oc -n openshift-logging get lokistack logging-loki -o yaml, read
  status.conditions. Typical causes: the Secret is missing or has a wrong key, the bucket does not
  exist, no default StorageClass (PVCs stay Pending)
- 1x.demo has one pod per component (two gateways) and no replication. Fine for class, not supported for
  production. 1x.pico is the smallest supported size
- The Route logging-loki is the gateway. Trainees query Loki through it in Step 2, with their
  own OpenShift token
</pre>

#### ADMIN - deploy Elasticsearch and Kibana
For Step 4, a small ELK stack in project elk: one Elasticsearch node and Kibana, security off
```
oc apply -f admin/elk.yaml
oc -n elk rollout status deploy/elasticsearch --timeout=300s
oc -n elk rollout status deploy/kibana --timeout=300s
oc -n elk exec deploy/elasticsearch -- curl -s localhost:9200
oc -n elk get route kibana
```

Expected output
<pre>
namespace/elk created
deployment.apps/elasticsearch created
service/elasticsearch created
deployment.apps/kibana created
service/kibana created
route.route.openshift.io/kibana created
deployment "elasticsearch" successfully rolled out
deployment "kibana" successfully rolled out
{
  "name" : "elasticsearch-7d5b9c8f6-q2m4x",
  "cluster_name" : "docker-cluster",
  "version" : {
    "number" : "8.19.26",
    ...
  },
  "tagline" : "You Know, for Search"
}
NAME     HOST/PORT                          PATH   SERVICES   PORT   TERMINATION   WILDCARD
kibana   kibana-elk.apps.ocp4.palmeto.org          kibana     http                 None
</pre>

Note
<pre>
- Images from docker.elastic.co (the cluster needs internet or a mirror). They run with
  OpenShift's random user ID under the default restricted SCC: Elastic builds them for that
- No security, no TLS, data in an emptyDir: a pod restart loses the indices. Classroom only.
  In production use Elastic's operator (ECK) or a managed Elasticsearch with TLS and a user
- Elasticsearch 9 also works: ClusterLogForwarder version 8 means "8 or newer"
</pre>

#### ADMIN - collect and forward logs: ClusterLogForwarder
Vector runs as the service account collector. It needs a role to read each log type it collects,
and one to write into the LokiStack. Then the ClusterLogForwarder says what goes where
```
oc -n openshift-logging create sa collector
oc -n openshift-logging adm policy add-cluster-role-to-user collect-application-logs -z collector
oc -n openshift-logging adm policy add-cluster-role-to-user collect-infrastructure-logs \
    -z collector
oc -n openshift-logging adm policy add-cluster-role-to-user logging-collector-logs-writer \
    -z collector
cat admin/clusterlogforwarder.yaml
oc apply -f admin/clusterlogforwarder.yaml
oc -n openshift-logging wait --for=condition=Ready clusterlogforwarder/collector --timeout=300s
oc -n openshift-logging rollout status ds/collector
oc -n openshift-logging get ds collector
```

Expected output
<pre>
serviceaccount/collector created
clusterrole.rbac.authorization.k8s.io/collect-application-logs added: "collector"
clusterrole.rbac.authorization.k8s.io/collect-infrastructure-logs added: "collector"
clusterrole.rbac.authorization.k8s.io/logging-collector-logs-writer added: "collector"
...
clusterlogforwarder.observability.openshift.io/collector created
clusterlogforwarder.observability.openshift.io/collector condition met
daemon set "collector" successfully rolled out
NAME        DESIRED   CURRENT   READY   UP-TO-DATE   AVAILABLE   NODE SELECTOR            AGE
collector   6         6         6       6            6           kubernetes.io/os=linux   40s
</pre>

Note
<pre>
- One collector pod per node (6 here: 3 masters + 3 workers). Each reads the container log files
  of its own node under /var/log/pods
- Not Ready: oc -n openshift-logging get clusterlogforwarder collector -o yaml shows the
  validation message in status.conditions (missing role, wrong output name, ...)
- Audit logs are not collected: add collect-audit-logs and the input audit if you want them.
  They are large
- infrastructure = pods in openshift-*, kube-* and default, plus the node journal. Remove it from
  inputRefs if Loki storage is short
</pre>

#### ADMIN - Logs in the web console, and what trainees may see
The UIPlugin adds Observe > Logs and the Aggregated Logs tab of a pod. logging-for-trainees.yaml
lets project admins read their project's logs in Loki, and lets everyone look at (not change) the
logging setup in openshift-logging
```
oc apply -f admin/logging-uiplugin.yaml
oc apply -f admin/logging-for-trainees.yaml
sleep 30
oc get uiplugin logging
oc get clusterrole admin -o yaml | grep -B2 -A6 'loki.grafana.com$'
```

Expected output
<pre>
uiplugin.observability.openshift.io/logging created
clusterrole.rbac.authorization.k8s.io/classroom-logging-application-view created
clusterrole.rbac.authorization.k8s.io/classroom-logging-reader created
rolebinding.rbac.authorization.k8s.io/classroom-logging-reader created
NAME      AGE
logging   30s
- apiGroups:
  - loki.grafana.com
  resourceNames:
  - logs
  resources:
  - application
  verbs:
  ...
</pre>

Note
<pre>
- The console shows "Web console update is available": reload the page. Observe > Logs appears
- The plugin also creates cluster-logging-application-view (and -infrastructure-, -audit-). A
  ClusterRoleBinding to one of them gives that log type for ALL projects. The aggregated role
  here gives application logs of the user's own projects only
- Trainees never see infrastructure or audit logs: that needs a cluster-wide role
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the Grafana lab app plus LogController.java)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day5/Logging-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

Build, deploy with 2 pods, and expose the app
```
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc scale deploy/hello-microservice --replicas=2
oc rollout status deploy/hello-microservice
oc expose svc/hello-microservice --port=8080
curl -s "http://hello-microservice-jegan.apps.ocp4.palmeto.org/order?item=book&qty=2"
```

Expected output
<pre>
...
Push successful
...
deployment.apps/hello-microservice scaled
deployment "hello-microservice" successfully rolled out
route.route.openshift.io/hello-microservice exposed
Order ord-1001 placed
</pre>

Send orders in the background for about 30 minutes: every 2 seconds one order (qty 1 to 8, so
some are large), every 20th round one failed payment
```
URL=http://hello-microservice-jegan.apps.ocp4.palmeto.org
for i in $(seq 900); do curl -s "$URL/order?item=$(shuf -n1 -e book pen mug)&qty=$(shuf -i 1-8 -n1)"
    [ $((i % 20)) -eq 0 ] && curl -s "$URL/fail"; sleep 2; done > /dev/null &
```

Expected output
<pre>
[1] 51734
</pre>

Note
<pre>
- Keep this terminal open: the loop runs in it. Kill it with kill %1
- Each pod counts its own order numbers from ord-1001
</pre>

#### 1. OpenShift Logging Overview
Every container writes its log to stdout. The node keeps it in a file, and oc logs reads that
file. Delete the pod and its log is gone
```
oc get pods -l deployment=hello-microservice
oc logs deploy/hello-microservice --tail=3
POD=$(oc get pods -l deployment=hello-microservice -o jsonpath='{.items[0].metadata.name}')
echo $POD
oc delete pod $POD
oc logs $POD
```

Expected output
<pre>
NAME                                  READY   STATUS    RESTARTS   AGE
hello-microservice-5c8d7b9f6d-k2x7q   1/1     Running   0          3m
hello-microservice-5c8d7b9f6d-w9r4m   1/1     Running   0          3m
2026-12-11T09:12:39.204Z  INFO 1 --- [hello-microservice] [nio-8080-exec-9] com.example.springboot.LogController     : Order placed
2026-12-11T09:12:41.207Z  INFO 1 --- [hello-microservice] [nio-8080-exec-1] com.example.springboot.LogController     : Order placed
2026-12-11T09:12:41.207Z  WARN 1 --- [hello-microservice] [nio-8080-exec-1] com.example.springboot.LogController     : Large order
hello-microservice-5c8d7b9f6d-k2x7q
pod "hello-microservice-5c8d7b9f6d-k2x7q" deleted
Error from server (NotFound): pods "hello-microservice-5c8d7b9f6d-k2x7q" not found
</pre>

OpenShift Logging keeps logs after the pod is gone, in one place for all pods and nodes
<pre>
  app container --stdout--> node file /var/log/pods/...  (what oc logs reads)
                                 |
                                 v
  Vector (collector)       one pod per node, DaemonSet in openshift-logging
                           adds kubernetes.* fields, sets level, sorts by log type
                                 |
              ClusterLogForwarder pipelines (log type -> output)
                 |                                     |
                 v                                     v
  LokiStack logging-loki                     Elasticsearch in project elk
  gateway checks your token and              (Step 4, any external store:
  project, then Loki stores to S3            Splunk, Kafka, syslog, CloudWatch...)
                 |
                 v
  Web console: Observe > Logs, pod Aggregated Logs tab (UIPlugin)

  Log types: application    = your pods (all projects except openshift-*, kube-*, default)
             infrastructure = OpenShift's own pods and the node journal
             audit          = API server and node audit logs (not collected in class)
</pre>

Look at the setup. The trainer gave everyone read access to openshift-logging
```
oc -n openshift-logging get clusterlogforwarder,lokistack
oc -n openshift-logging get ds collector
oc -n openshift-logging get clusterlogforwarder collector \
    -o jsonpath='{range .spec.pipelines[*]}{.name}: {.inputRefs} -> {.outputRefs}{"\n"}{end}'
oc auth can-i get application.loki.grafana.com/logs -n jegan
oc auth can-i get application.loki.grafana.com/logs -n default
```

Expected output
<pre>
NAME                                                          AGE
clusterlogforwarder.observability.openshift.io/collector      1d

NAME                                         AGE
lokistack.loki.grafana.com/logging-loki      1d
NAME        DESIRED   CURRENT   READY   UP-TO-DATE   AVAILABLE   NODE SELECTOR            AGE
collector   6         6         6       6            6           kubernetes.io/os=linux   1d
logs-to-loki: ["application","infrastructure"] -> ["default-lokistack"]
apps-to-elasticsearch: ["classroom-apps"] -> ["elasticsearch"]
Warning: the server doesn't have a resource type 'application' in group 'loki.grafana.com'
yes
Warning: the server doesn't have a resource type 'application' in group 'loki.grafana.com'
no
</pre>

Note
<pre>
- oc logs and the console's Logs tab still work as before: they read the node file, live
- application.loki.grafana.com/logs is not a real API object. The Loki gateway asks the API server
  "may this user get it in this project?" for every query. yes in jegan (your project), no in
  default. The warning just says the type does not exist as an object
- One ClusterLogForwarder can have many pipelines. Each takes inputs (log types or your own
  input, like classroom-apps), optional filters, and sends to one or more outputs
</pre>

#### 2. Loki and Vector
Loki stores log lines in streams. A stream is one set of labels (namespace, pod, container, log
type). It indexes only the labels, not the text, so it stays small. Ask Loki through the gateway
Route with your own token: the application tenant, your project only
```
LOKI=https://logging-loki-openshift-logging.apps.ocp4.palmeto.org/api/logs/v1/application
AUTH="Authorization: Bearer $(oc whoami -t)"
curl -sk -H "$AUTH" "$LOKI/loki/api/v1/labels" | jq -r '.data[]'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/label/kubernetes_pod_name/values" \
    --data-urlencode 'query={kubernetes_namespace_name="jegan"}' | jq -r '.data[]'
```

Expected output
<pre>
k8s_container_name
k8s_namespace_name
k8s_node_name
k8s_pod_name
kubernetes_container_name
kubernetes_host
kubernetes_namespace_name
kubernetes_pod_name
log_type
openshift_log_type
hello-microservice-1-build
hello-microservice-5c8d7b9f6d-k2x7q
hello-microservice-5c8d7b9f6d-pz6tn
hello-microservice-5c8d7b9f6d-w9r4m
</pre>

The pod you deleted in Step 1 is still there. Read its last log line, as Vector sent it
```
Q="{kubernetes_namespace_name=\"jegan\", kubernetes_pod_name=\"$POD\"}"
echo "$Q"
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=1h -d limit=1 | jq '.data.result[0].values[0][1] | fromjson'
```

Expected output
<pre>
{kubernetes_namespace_name="jegan", kubernetes_pod_name="hello-microservice-5c8d7b9f6d-k2x7q"}
{
  "@timestamp": "2026-12-11T09:13:02.851339514Z",
  "hostname": "worker-2.ocp4.palmeto.org",
  "kubernetes": {
    "container_name": "hello-microservice",
    "labels": {
      "deployment": "hello-microservice",
      "pod-template-hash": "5c8d7b9f6d"
    },
    "namespace_name": "jegan",
    "pod_name": "hello-microservice-5c8d7b9f6d-k2x7q",
    ...
  },
  "level": "info",
  "log_source": "container",
  "log_type": "application",
  "message": "2026-12-11T09:13:02.851Z  INFO 1 --- [hello-microservice] [tomcat-shutdown] o.s.boot.tomcat.GracefulShutdown         : Graceful shutdown complete",
  "openshift": {
    "cluster_id": "...",
    "sequence": 1765444382851339514
  },
  "timestamp": "2026-12-11T09:13:02.851339514Z"
}
</pre>

LogQL: a stream selector in {}, then filters. |= keeps lines that contain a text. | json turns
the fields of Vector's record into labels you can filter on, such as level
```
Q='{kubernetes_namespace_name="jegan"} |= "Large order"'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=10m -d limit=3 | jq -r '.data.result[].values[][1] | fromjson | .message'
Q='{kubernetes_namespace_name="jegan"} | json | level="error"'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -d since=10m -d limit=2 | jq -r '.data.result[].values[][1] | fromjson | .message'
```

Expected output
<pre>
2026-12-11T09:20:15.533Z  WARN 1 --- [hello-microservice] [nio-8080-exec-4] com.example.springboot.LogController     : Large order
2026-12-11T09:20:09.520Z  WARN 1 --- [hello-microservice] [nio-8080-exec-1] com.example.springboot.LogController     : Large order
2026-12-11T09:20:03.509Z  WARN 1 --- [hello-microservice] [nio-8080-exec-8] com.example.springboot.LogController     : Large order
	at org.apache.catalina.core.ErrorReportValve.invoke(ErrorReportValve.java:86) ~[...]
2026-12-11T09:19:21.418Z ERROR 1 --- [hello-microservice] [nio-8080-exec-6] com.example.springboot.LogController     : Payment failed
</pre>

Metric queries count lines, like PromQL counts samples. Lines per level in the last 10 minutes,
and what happens outside your project
```
Q='sum by (level) (count_over_time({kubernetes_namespace_name="jegan"} | json [10m]))'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query" --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric.level, .value[1]]'
Q='{kubernetes_namespace_name="elk"}'
curl -sk -H "$AUTH" -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$Q" \
    -o /dev/null -w '%{http_code}\n'
INFRA=https://logging-loki-openshift-logging.apps.ocp4.palmeto.org/api/logs/v1/infrastructure
curl -sk -H "$AUTH" "$INFRA/loki/api/v1/labels" -o /dev/null -w '%{http_code}\n'
```

Expected output
<pre>
["default","52"]
["error","3"]
["info","301"]
["warn","112"]
403
403
</pre>

Note
<pre>
- Vector sets level itself: it looks for INFO, WARN, ERROR... in the line. The stack trace lines
  of /fail are separate lines without a level word: "default", or "error" when they contain
  ErrorReportValve. Step 5 fixes that with JSON logs
- A stack trace is 50 lines in the file, so 50 entries in Loki. Search one: |= "Payment failed"
  finds only the first line
- Labels: kubernetes_* (ViaQ data model, the default) and k8s_* (OpenTelemetry names) hold the
  same values. Both work in queries
- 403 on elk: you have no role there. 403 on infrastructure: that tenant needs a cluster-wide role
- Every query needs a namespace in the selector. Without one the gateway cannot check your
  rights and answers 403 (cluster admins excepted)
- The token from oc whoami -t expires with your login session. After oc login again, set AUTH again
</pre>

#### 3. Viewing Logs in the Web Console
Open https://console-openshift-console.apps.ocp4.palmeto.org, log in as jegan, project jegan
<pre>
1. Workloads > Pods > one hello-microservice pod > Logs tab. Live lines of the running container,
   read from the node like oc logs. Gone when the pod is gone
2. Same pod > Aggregated Logs tab. The same lines from Loki, with a histogram on top and a
   Severity column (info, warning, error, other)
3. Observe > Logs. As a non-admin, pick a namespace first: filter drop-down Namespaces > jegan.
   Time range Last 15 minutes, Run Query. All lines of both pods (and of the deleted one)
4. Severity > warning: only the Large order lines. Add error: the Payment failed lines
5. Filter drop-down Content, type Payment failed, Enter. Then clear it, set Pods > the pod you
   deleted in Step 1 (its name is in $POD): its logs, up to the graceful shutdown
6. Show Resources: namespace, pod and container on every line. Click a line to see all fields
7. Show Query: the LogQL the filters built. Replace it with this query and click Run Query.
   Same answer as the curl in Step 2
     { kubernetes_namespace_name="jegan" } | json | level="warn" |= "Large order"
8. Show Histogram: lines per minute, colored by severity. Export as CSV saves what you see
</pre>

Note
<pre>
- Observe > Logs is in the Administrator view. In consoles that still have a Developer view:
  Observe > Logs tab, scoped to the current project
- "You do not have permission to view logs in the selected namespace": a namespace you have no
  role in, or the trainer's ADMIN role (classroom-logging-application-view) is missing
- The Tenant drop-down shows application. infrastructure and audit need cluster-wide roles
- Streaming (Start streaming) shows new lines as they arrive, like oc logs -f, from Loki
</pre>

#### 4. Forwarding Logs to ELK
The ClusterLogForwarder has a second pipeline: application logs also go to Elasticsearch in
project elk, one index per project (app-jegan). Your pod can reach it, no password
```
oc -n openshift-logging get clusterlogforwarder collector \
    -o jsonpath='{.spec.outputs[?(@.name=="elasticsearch")]}' | jq .
ES=http://elasticsearch.elk.svc:9200
oc exec deploy/hello-microservice -- curl -s "$ES/_cat/indices/app-*?v&h=index,docs.count"
```

Expected output
<pre>
{
  "elasticsearch": {
    "index": "app-{.kubernetes.namespace_name||\"none\"}",
    "url": "http://elasticsearch.elk.svc:9200",
    "version": 8
  },
  "name": "elasticsearch",
  "type": "elasticsearch"
}
index        docs.count
app-jegan          1184
app-kumar          1032
...
</pre>

Search your index. Elasticsearch indexes every field, the message text too, so you can search
for words and filter on fields together
```
QUERY='{"size":3,"sort":[{"@timestamp":"desc"}],"query":{"match_phrase":{"message":"Large order"}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.hits.hits[]._source | [.kubernetes.pod_name, .level, .message[0:40]]'
QUERY='{"size":0,"aggs":{"pods":{"terms":{"field":"kubernetes.pod_name.keyword"}}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.aggregations.pods.buckets[] | [.key, .doc_count]'
```

Expected output
<pre>
["hello-microservice-5c8d7b9f6d-w9r4m","warn","2026-12-11T09:24:41.612Z  WARN 1 --- [h"]
["hello-microservice-5c8d7b9f6d-pz6tn","warn","2026-12-11T09:24:35.598Z  WARN 1 --- [h"]
["hello-microservice-5c8d7b9f6d-pz6tn","warn","2026-12-11T09:24:27.581Z  WARN 1 --- [h"]
["hello-microservice-5c8d7b9f6d-w9r4m",612]
["hello-microservice-5c8d7b9f6d-pz6tn",488]
["hello-microservice-5c8d7b9f6d-k2x7q",84]
</pre>

Now in Kibana: http://kibana-elk.apps.ocp4.palmeto.org
<pre>
1. Menu > Discover > Create data view. Name: jegan. Index pattern: app-jegan*.
   Timestamp field: @timestamp. Save data view to Kibana
2. Last 15 minutes. Search (KQL): message : "Large order". The pod name is in kubernetes.pod_name
3. Left field list: click level > Visualize, or add kubernetes.pod_name and message as columns
4. Search level : "error": the Payment failed line, and stack trace lines one document each
</pre>

Note
<pre>
- Loki and Elasticsearch get the same lines from the same Vector pods. Loki indexes labels only
  (cheap, needs a selector); Elasticsearch indexes every word and field (fast search, more disk)
- Other outputs work the same way: type splunk, kafka, syslog, cloudwatch, googleCloudLogging,
  http, otlp... Add an output, add a pipeline
- The index keeps your logs from every lab since the forwarder was created, so counts are
  higher than this lab's traffic
- Classroom only: no security, every trainee can read every index. The trainer deletes the
  indices after class (ADMIN clean up at the end)
</pre>

#### 5. Structured JSON Logging in Spring Boot
The code logs orderId, item and qty as key-value pairs. The text format does not print them
```
grep -A4 'atInfo' ~/spring-ms/src/main/java/com/example/springboot/LogController.java
oc logs -l deployment=hello-microservice --tail=20 | grep 'Order placed' | tail -1
```

Expected output
<pre>
        log.atInfo()
                .addKeyValue("orderId", orderId)
                .addKeyValue("item", item)
                .addKeyValue("qty", qty)
                .log("Order placed");
2026-12-11T09:25:03.661Z  INFO 1 --- [hello-microservice] [nio-8080-exec-2] com.example.springboot.LogController     : Order placed
</pre>

Spring Boot writes JSON with one property, no code change and no new dependency:
logging.structured.format.console=ecs (Elastic Common Schema). Set it as an environment variable
```
oc set env deploy/hello-microservice LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs
oc rollout status deploy/hello-microservice
sleep 20
oc logs -l deployment=hello-microservice --tail=20 | grep '"Large order"' | tail -1 | jq .
```

Expected output
<pre>
deployment.apps/hello-microservice updated
deployment "hello-microservice" successfully rolled out
{
  "@timestamp": "2026-12-11T09:26:11.704400175Z",
  "log": {
    "level": "WARN",
    "logger": "com.example.springboot.LogController"
  },
  "process": {
    "pid": 1,
    "thread": {
      "name": "http-nio-8080-exec-2"
    }
  },
  "service": {
    "name": "hello-microservice",
    "version": "1.0"
  },
  "message": "Large order",
  "orderId": "ord-1004",
  "qty": 7,
  "ecs": {
    "version": "8.11"
  }
}
</pre>

A stack trace is now part of one line: the field error.stack_trace
```
curl -s http://hello-microservice-jegan.apps.ocp4.palmeto.org/fail
sleep 2
F='{message, orderId, type: .error.type, lines: (.error.stack_trace | split("\n") | length)}'
oc logs -l deployment=hello-microservice --tail=50 | grep '"Payment failed"' | tail -1 | jq "$F"
```

Expected output
<pre>
Payment failed, see the log
{
  "message": "Payment failed",
  "orderId": "ord-1009",
  "type": "java.lang.NumberFormatException",
  "lines": 52
}
</pre>

In Loki, Vector's record has the JSON line as a string in message. Parse twice: | json msg="message"
takes it out, line_format makes it the line, the second | json turns its fields into labels
(log.level becomes log_level, nested fields join with _). Then filter on any field
```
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
```

Expected output
<pre>
{"orderId":"ord-1012","item":"mug","qty":"8","message":"Order placed"}
{"orderId":"ord-1012","item":"mug","qty":"8","message":"Large order"}
{"orderId":"ord-1010","item":"book","qty":"6","message":"Order placed"}
["book","48"]
["mug","51"]
["pen","45"]
{"orderId":"ord-1009","error_type":"java.lang.NumberFormatException","log_level":"ERROR"}
</pre>

In the console: Observe > Logs, namespace jegan, Show Query, and run
<pre>
{ kubernetes_namespace_name="jegan" } | json msg="message" | line_format "{{.msg}}" | json | qty > 5
</pre>
Each line is now the app's JSON. Severity filters still work: Vector finds "level":"WARN" in it

In Elasticsearch, the forwarder's parse filter already turned the JSON line into the object
structured. Search and add up by field, no text matching
```
QUERY='{"size":2,"sort":[{"@timestamp":"desc"}],"query":{"range":{"structured.qty":{"gt":5}}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.hits.hits[]._source.structured | {orderId, item, qty, message, level: .log.level}'
QUERY='{"size":0,"aggs":{"items":{"terms":{"field":"structured.item.keyword"},'
QUERY+='"aggs":{"qty":{"sum":{"field":"structured.qty"}}}}}}'
oc exec deploy/hello-microservice -- curl -s "$ES/app-jegan/_search" \
    -H 'Content-Type: application/json' -d "$QUERY" \
    | jq -c '.aggregations.items.buckets[] | [.key, .doc_count, .qty.value]'
```

Expected output
<pre>
{"orderId":"ord-1014","item":"pen","qty":7,"message":"Large order","level":"WARN"}
{"orderId":"ord-1014","item":"pen","qty":7,"message":"Order placed","level":"INFO"}
["mug",58,301]
["book",55,262]
["pen",52,247]
</pre>

In Kibana: Stack Management > Data views > jegan > Refresh field list (new fields), then Discover
<pre>
1. structured.qty > 5 and structured.message : "Order placed"
2. structured.log.level : "ERROR": one document per failure, the whole trace in
   structured.error.stack_trace
3. structured.orderId : "ord-1012": everything logged for that order, on one pod
</pre>

Other formats: logstash (Logstash JSON) and gelf (Graylog) work the same way
```
oc set env deploy/hello-microservice LOGGING_STRUCTURED_FORMAT_CONSOLE=logstash
oc rollout status deploy/hello-microservice
sleep 20
oc logs -l deployment=hello-microservice --tail=20 | grep '"Large order"' | tail -1 | jq .
oc set env deploy/hello-microservice LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs
```

Expected output
<pre>
deployment.apps/hello-microservice updated
deployment "hello-microservice" successfully rolled out
{
  "@timestamp": "2026-12-11T09:31:20.873745714Z",
  "@version": "1",
  "message": "Large order",
  "logger_name": "com.example.springboot.LogController",
  "thread_name": "http-nio-8080-exec-3",
  "level": "WARN",
  "level_value": 30000,
  "orderId": "ord-1002",
  "qty": 8
}
deployment.apps/hello-microservice updated
</pre>

Note
<pre>
- Spring Boot 3.4 and newer: logging.structured.format.console takes ecs, logstash or gelf. For a
  log file: logging.structured.format.file No Logback XML, no logstash-logback-encoder needed
- Here it is an environment variable, so you can switch without a rebuild. In application.yaml:
    logging:
      structured:
        format:
          console: ecs
- Key-value pairs (log.atInfo().addKeyValue(...)) and MDC entries become top-level JSON fields
- More ECS settings: logging.structured.ecs.service.name, .version, .environment.
  logging.structured.json.exclude / .include / .rename / .add change the fields
- Pick one format for all services, so the same query works on all of them
- In Loki, keep labels few (namespace, pod, container) and fields in the line. Never make
  orderId a label: every value would be a new stream
- JSON is harder to read in oc logs. Read it with jq, or keep text locally (the property is
  only set in OpenShift)
</pre>

#### Clean up
```
kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

Note
<pre>
- Loki keeps your logs 7 days (LokiStack retention). The index app-jegan stays in Elasticsearch
  until the trainer deletes it
</pre>

#### ADMIN - clean up after class
Empty Elasticsearch (its data is in an emptyDir, a new pod starts empty), or delete the ELK and
MinIO projects. Remove the logging stack in reverse order if the cluster does not keep it
```
oc -n elk rollout restart deploy/elasticsearch
oc delete -f admin/elk.yaml
oc delete -f admin/logging-uiplugin.yaml -f admin/logging-for-trainees.yaml
oc delete -f admin/clusterlogforwarder.yaml
oc -n openshift-logging delete lokistack logging-loki
oc -n openshift-logging delete pvc --all
oc -n openshift-logging delete secret logging-loki-s3
oc delete -f admin/minio.yaml
```

Expected output
<pre>
deployment.apps/elasticsearch restarted
namespace "elk" deleted
...
lokistack.loki.grafana.com "logging-loki" deleted
...
namespace "minio" deleted
</pre>
