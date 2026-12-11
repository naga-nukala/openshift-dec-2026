# Day 5

## Lab - Monitoring with Prometheus

Note
<pre>
- Replace jegan with your Linux user everywhere, including the Route host hello-microservice-jegan...
- Lab files: ~/openshift-dec-2026/Day5/Monitoring-Prometheus-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class.
  Trainees skip them
- The app is the one from the Deployment Strategies lab plus Micrometer's Prometheus registry and
  one new class: MetricsController.java (/greet counts greetings, /work is timed)
- YAML files are in openshift/
</pre>

Topics
<pre>
1. Monitoring for User-defined Projects       -> platform metrics for your pods, no app metrics yet
2. Exposing Spring Boot Metrics using Micrometer -> /actuator/prometheus on port 8081
3. ServiceMonitor                             -> Service hello-metrics + ServiceMonitor, up = 1
4. Custom Application Metrics                 -> hello_greetings_total, hello_work_seconds
5. PromQL Basics                              -> rate, sum by, increase, histogram_quantile
6. Viewing Metrics in the Web Console         -> Observe > Metrics, Observe > Targets, pod Metrics tab
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - enable monitoring for user-defined projects
OpenShift ships two Prometheus stacks. The platform one (openshift-monitoring) is always on and
scrapes the cluster. The user workload one scrapes your apps. It is off until this ConfigMap turns it on
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Monitoring-Prometheus-hello-microservice-code/openshift
oc -n openshift-monitoring get configmap cluster-monitoring-config -o yaml
oc create -f admin/cluster-monitoring-config.yaml
until oc -n openshift-user-workload-monitoring get pod prometheus-user-workload-0 >/dev/null 2>&1; do
    sleep 10; done
oc -n openshift-user-workload-monitoring wait --for=condition=Ready pod --all --timeout=300s
oc -n openshift-user-workload-monitoring get pods
```

Expected output
<pre>
Error from server (NotFound): configmaps "cluster-monitoring-config" not found
configmap/cluster-monitoring-config created
pod/prometheus-operator-5d8b7c9f4-x2k7p condition met
pod/prometheus-user-workload-0 condition met
pod/prometheus-user-workload-1 condition met
pod/thanos-ruler-user-workload-0 condition met
pod/thanos-ruler-user-workload-1 condition met
NAME                                  READY   STATUS    RESTARTS   AGE
prometheus-operator-5d8b7c9f4-x2k7p   2/2     Running   0          95s
prometheus-user-workload-0            6/6     Running   0          80s
prometheus-user-workload-1            6/6     Running   0          80s
thanos-ruler-user-workload-0          4/4     Running   0          80s
thanos-ruler-user-workload-1          4/4     Running   0          80s
</pre>

Note
<pre>
- The first command shows whether the ConfigMap already exists. If it does (it holds other
  monitoring settings such as storage or retention), oc create answers AlreadyExists. Then do
  not replace it: run oc -n openshift-monitoring edit configmap cluster-monitoring-config and
  add the line enableUserWorkload: true under config.yaml: |
- Nothing else to install: the user workload stack is part of OpenShift
- One Prometheus pair now serves every project. Thanos Querier (openshift-monitoring) answers
  queries over both stacks
</pre>

#### ADMIN - let trainees create ServiceMonitors in their own projects
Creating a ServiceMonitor needs the monitoring-edit role. Viewing PrometheusRules needs
monitoring-rules-view. OpenShift binds them per project, but each trainee's project jegan is
created and deleted in every lab. So add the same rights to the admin role, which every
project creator gets
```
oc apply -f admin/monitoring-for-project-admins.yaml
oc get clusterrole monitoring-edit monitoring-rules-view
oc get clusterrole admin -o yaml | grep -B2 -A6 servicemonitors
```

Expected output
<pre>
clusterrole.rbac.authorization.k8s.io/classroom-monitoring-edit created
NAME                    CREATED AT
monitoring-edit         2026-06-02T10:14:51Z
monitoring-rules-view   2026-06-02T10:14:51Z
- apiGroups:
  - monitoring.coreos.com
  resources:
  - podmonitors
  - prometheusrules
  - servicemonitors
  verbs:
  - create
  ...
</pre>

Note
<pre>
- The documented way binds the role per project, once the project exists:
  oc adm policy add-cluster-role-to-user monitoring-edit jegan -n jegan
  oc adm policy add-cluster-role-to-user monitoring-rules-view jegan -n jegan
  Use it for long-lived projects such as jegan-booknook-dev
- Viewing metrics needs no extra role: the view role on a project is enough
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the Deployment Strategies app plus MetricsController.java)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day5/Monitoring-Prometheus-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

Build, deploy 2 pods and expose port 8080 with a Route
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
curl -s http://hello-microservice-jegan.apps.ocp4.palmeto.org/greet?lang=fr
```

Expected output
<pre>
...
Push successful
...
deployment.apps/hello-microservice scaled
deployment "hello-microservice" successfully rolled out
route.route.openshift.io/hello-microservice exposed
Bonjour
</pre>

#### 1. Monitoring for User-defined Projects
Your project already has platform metrics: CPU and memory of every container, collected by the
kubelet. Ask Thanos Querier for them. Port 9092 answers only for the project you name, with your own
token, so you need no extra role
```
TOKEN=$(oc whoami -t)
THANOS=https://thanos-querier.openshift-monitoring.svc:9092/api/v1/query
oc auth can-i create servicemonitors
Q='sum by (pod) (container_memory_working_set_bytes{container="hello-microservice"})'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
yes
[{"pod":"hello-microservice-7c9d8b6f5-2xk4p"},"231784448"]
[{"pod":"hello-microservice-7c9d8b6f5-q8w2e"},"228519936"]
</pre>

Now ask for the metrics the app itself would publish. There are none yet: nothing scrapes the app
```
Q='up'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
(no output: the result list is empty)
</pre>

Note
<pre>
- Keep this terminal: TOKEN, THANOS and Q are used again in Steps 3 to 5. In a new terminal, run
  the first two lines of this step again
- The query runs inside your pod because port 9092 is a cluster-internal Service
- namespace=jegan is required on port 9092. Thanos adds namespace="jegan" to every query, so you
  only ever see your own project
- up is 1 for every target Prometheus scraped successfully, 0 for a failed scrape
- Two stacks, one query API: container_* metrics come from platform Prometheus, your app metrics
  will come from user workload Prometheus (ADMIN step)
</pre>

#### 2. Exposing Spring Boot Metrics using Micrometer
Micrometer is the metrics library inside Spring Boot Actuator. One dependency adds the Prometheus
format, and one line in application.yaml exposes the endpoint
```
cd ~/spring-ms
grep -B1 -A2 'micrometer-registry-prometheus' pom.xml
sed -n '/^management:/,/http.server.requests/p' src/main/resources/application.yaml
```

Expected output
<pre>
    &lt;dependency&gt;
      &lt;groupId&gt;io.micrometer&lt;/groupId&gt;
      &lt;artifactId&gt;micrometer-registry-prometheus&lt;/artifactId&gt;
    &lt;/dependency&gt;
management:
  server:
    port: 8081
  endpoints:
    web:
      exposure:
        include: health,info,refresh,prometheus
  metrics:
    tags:
      application: ${spring.application.name}   # one label on every metric
    distribution:
      percentiles-histogram:
        http.server.requests: true             # buckets for histogram_quantile()
</pre>

Read the endpoint inside the pod, on the management port 8081
```
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/prometheus | head -3
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/prometheus \
    | grep -E '^jvm_memory_used_bytes.*area="heap"|^http_server_requests_seconds_count'
```

Expected output
<pre>
# HELP application_ready_time_seconds Time taken for the application to be ready to service requests
# TYPE application_ready_time_seconds gauge
application_ready_time_seconds{application="hello-microservice",main_application_class=...} 9.87
jvm_memory_used_bytes{application="hello-microservice",area="heap",id="G1 Eden Space"} 2.9360128E7
jvm_memory_used_bytes{application="hello-microservice",area="heap",id="G1 Old Gen"} 2.2955616E7
jvm_memory_used_bytes{application="hello-microservice",area="heap",id="G1 Survivor Space"} 4594368.0
http_server_requests_seconds_count{application="hello-microservice",error="none",exception="none",
method="GET",outcome="SUCCESS",status="200",uri="/greet"} 1
</pre>

The Route goes to port 8080, so the metrics stay private
```
curl -s -o /dev/null -w '%{http_code}\n' \
    http://hello-microservice-jegan.apps.ocp4.palmeto.org/actuator/prometheus
```

Expected output
<pre>
404
</pre>

Note
<pre>
- Micrometer names use dots: http.server.requests. The Prometheus format turns them into
  http_server_requests_seconds_count, _sum, _max and _bucket (seconds is the base unit)
- Every line is one time series: a metric name plus a set of labels, and a number
- Each pod serves its own numbers. Prometheus collects them all in Step 3
- Without micrometer-registry-prometheus, /actuator/prometheus returns 404 on port 8081 too
</pre>

#### 3. ServiceMonitor
Prometheus finds targets through a ServiceMonitor: it selects Services by label, and scrapes every
pod behind them on a named port. The Service from oc new-app has no port 8081, so add one
```
cd ~/openshift-dec-2026/Day5/Monitoring-Prometheus-hello-microservice-code
cat openshift/hello-metrics-service.yaml openshift/hello-servicemonitor.yaml
oc apply -f openshift/hello-metrics-service.yaml
oc apply -f openshift/hello-servicemonitor.yaml
oc get servicemonitor
oc get endpointslices -l kubernetes.io/service-name=hello-metrics
```

Expected output
<pre>
apiVersion: v1
kind: Service
metadata:
  name: hello-metrics
  labels:
    app: hello-metrics
spec:
  selector:
    deployment: hello-microservice
  ports:
  - name: metrics
    port: 8081
    targetPort: 8081
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: hello-microservice
spec:
  selector:
    matchLabels:
      app: hello-metrics
  endpoints:
  - port: metrics
    path: /actuator/prometheus
    interval: 15s
service/hello-metrics created
servicemonitor.monitoring.coreos.com/hello-microservice created
NAME                 AGE
hello-microservice   2s
NAME                  ADDRESSTYPE   PORTS   ENDPOINTS                  AGE
hello-metrics-x7k2p   IPv4          8081    10.128.2.41,10.131.0.27    2s
</pre>

Wait one minute for the first scrapes, then ask for up again, and look at the labels of one series
```
sleep 60
Q='up'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric.job, .metric.pod, .value[1]]'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" | jq '.data.result[0].metric'
```

Expected output
<pre>
["hello-metrics","hello-microservice-7c9d8b6f5-2xk4p","1"]
["hello-metrics","hello-microservice-7c9d8b6f5-q8w2e","1"]
{
  "__name__": "up",
  "container": "hello-microservice",
  "endpoint": "metrics",
  "instance": "10.128.2.41:8081",
  "job": "hello-metrics",
  "namespace": "jegan",
  "pod": "hello-microservice-7c9d8b6f5-2xk4p",
  "prometheus": "openshift-user-workload-monitoring/user-workload",
  "service": "hello-metrics"
}
</pre>

Note
<pre>
- Chain: ServiceMonitor selector -> Service label app=hello-metrics -> port name metrics ->
  every Ready pod behind the Service. One target per pod
- Prometheus adds namespace, pod, service, job and instance to every series it scrapes
- The ServiceMonitor must be in the same project as the Service
- Scale to 3 pods and a third target appears by itself: no change to the ServiceMonitor
- No Service? A PodMonitor selects pods directly
</pre>

#### 4. Custom Application Metrics
MetricsController.java adds two metrics of its own. A Counter only goes up: greetings served, with a
lang label. A Timer records how long each /work call takes, with histogram buckets
```
cd ~/spring-ms
grep -A4 'Timer.builder\|Counter.builder' src/main/java/com/example/springboot/MetricsController.java
```

Expected output
<pre>
        this.workTimer = Timer.builder("hello.work")
                .description("Time spent in /work")
                .publishPercentileHistogram()      // buckets for histogram_quantile()
                .register(registry);
    }
--
        Counter.builder("hello.greetings")
                .description("Greetings served, by language")
                .tag("lang", tag)
                .register(registry)
                .increment();
</pre>

Send traffic in the background for about 6 minutes: every round 1 en greeting and 1 /work call,
1 fr greeting every 2nd round, 1 es greeting every 4th round
```
URL=http://hello-microservice-jegan.apps.ocp4.palmeto.org
for i in $(seq 400); do
    curl -s "$URL/greet?lang=en"; curl -s "$URL/work"
    [ $((i % 2)) -eq 0 ] && curl -s "$URL/greet?lang=fr"
    [ $((i % 4)) -eq 0 ] && curl -s "$URL/greet?lang=es"
    sleep 0.5
done > /dev/null &
sleep 30
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/prometheus \
    | grep -E '^hello_greetings_total|^hello_work_seconds_(count|sum|max)'
```

Expected output
<pre>
[1] 52817
hello_greetings_total{application="hello-microservice",lang="en"} 18.0
hello_greetings_total{application="hello-microservice",lang="es"} 4.0
hello_greetings_total{application="hello-microservice",lang="fr"} 9.0
hello_work_seconds_count{application="hello-microservice"} 17
hello_work_seconds_sum{application="hello-microservice"} 4.873
hello_work_seconds_max{application="hello-microservice"} 0.492
</pre>

Note
<pre>
- These are the numbers of one pod only. The Route spreads traffic over both pods
- Prometheus names: hello.greetings -> hello_greetings_total (counter),
  hello.work -> hello_work_seconds_count, _sum, _max and _bucket (timer)
- Counter: how many. Timer: how many and how long. Gauge: a current value that goes up and down
- Label values must be a small fixed set: the app maps any unknown lang to "other". A label per
  user name or order id makes a new time series per value and can overload Prometheus
- @Timed and @Counted on a method do the same with an annotation, once AspectJ is on the classpath
</pre>

#### 5. PromQL Basics
Same query command, different Q. Run each block while the traffic loop runs.
A counter only grows, so rate() turns it into per-second speed
```
Q='sum by (lang) (rate(hello_greetings_total[2m]))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
[{"lang":"en"},"1.1533333333333333"]
[{"lang":"es"},"0.2866666666666667"]
[{"lang":"fr"},"0.5733333333333334"]
</pre>

increase() gives the count over a window. sum adds up both pods
```
Q='sum(increase(hello_greetings_total[5m]))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
[{},"597.2"]
</pre>

95th percentile of /work in seconds: 95 of 100 calls were faster than this
```
Q='histogram_quantile(0.95, sum by (le) (rate(hello_work_seconds_bucket[2m])))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
[{},"0.4767"]
</pre>

Requests per second for each URL, from Spring Boot's own http.server.requests metric
```
Q='sum by (uri) (rate(http_server_requests_seconds_count[2m]))'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
[{"uri":"/greet"},"2.0133333333333336"]
[{"uri":"/work"},"1.1533333333333333"]
</pre>

Heap used per pod in MiB, with a filter on a label
```
Q='sum by (pod) (jvm_memory_used_bytes{area="heap"}) / 1024 / 1024'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric, .value[1]]'
```

Expected output
<pre>
[{"pod":"hello-microservice-7c9d8b6f5-2xk4p"},"61.84"]
[{"pod":"hello-microservice-7c9d8b6f5-q8w2e"},"58.27"]
</pre>

Note
<pre>
- {label="value"} filters, =~ matches a regex: http_server_requests_seconds_count{status=~"5.."}
- rate(x[2m]): per-second speed of a counter over the last 2 minutes. It handles pod restarts
- increase(x[5m]): how much a counter grew in 5 minutes (rate x 300)
- sum by (label): add up the series and keep only that label. Without by: one total
- histogram_quantile(q, sum by (le) (rate(x_bucket[w]))): a percentile from histogram buckets
- Make the window at least 4 times the scrape interval: 1m or more for 15s
- Numbers are averages over the window, so they differ a little from run to run
</pre>

#### 6. Viewing Metrics in the Web Console
Run the traffic loop from Step 4 again if it has finished. Then open
https://console-openshift-console.apps.ocp4.palmeto.org and log in as jegan
<pre>
1. Observe > Metrics. Choose Project: jegan at the top
2. Type in the expression box: sum by (lang) (rate(hello_greetings_total[2m]))
   and click Run queries. The graph shows 3 lines (en about twice fr, fr about twice es),
   the table below shows the current values
3. Click Add query, type histogram_quantile(0.95, sum by (le) (rate(hello_work_seconds_bucket[2m])))
   and Run queries. Hide the first query with its switch to see only the new line
4. Change the time range above the graph to 30 minutes, and zoom by dragging over the graph
5. Type hello_ in a new expression box: the console suggests every metric name it knows
6. Observe > Targets. Filter Source: User. Two targets for hello-metrics, Status Up,
   with the last scrape time and duration
7. Workloads > Pods > one hello-microservice pod > Metrics tab: memory, CPU, filesystem and
   network of that pod, from the platform metrics of Step 1
</pre>

Note
<pre>
- The console uses the same Thanos Querier as Steps 1 to 5, with your login
- A developer sees only projects where they have the view role
- Observe > Dashboards also has ready-made graphs per project. Alerts on these metrics
  (PrometheusRule) come in a later lab
- If the Observe menu is missing, you are in the Developer view: switch to the default view
  at the top of the left menu
</pre>

#### Clean up
```
kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

## Lab - Alerts

Note
<pre>
- Replace jegan with your Linux user everywhere, including the Route host hello-microservice-jegan...
- Lab files: ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class.
  Trainees skip them
- The app is the one from the Monitoring with Prometheus lab plus one new class:
  AlertWebhookController.java (POST /alerts logs every alert Alertmanager sends)
- The alerts use the custom metric hello_greetings_total from that lab
- YAML files are in openshift/
</pre>

Topics
<pre>
1. PrometheusRule                 -> 2 alerting rules: HelloUnknownLanguage, HelloMicroserviceDown
2. Creating Application Alerts    -> greet in German until HelloUnknownLanguage fires
3. Viewing and Silencing Alerts   -> Alertmanager API and Observe > Alerting: silence, expire
4. Alertmanager Overview          -> AlertmanagerConfig sends alerts to a webhook in your project
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - check monitoring for user-defined projects
The alerts need the metrics of the Monitoring with Prometheus lab. Its ADMIN steps must be done:
the user workload Prometheus runs, and ServiceMonitor and PrometheusRule rights are part of admin
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code/openshift
oc -n openshift-user-workload-monitoring get pods
oc get clusterrole classroom-monitoring-edit
```

Expected output
<pre>
NAME                                  READY   STATUS    RESTARTS   AGE
prometheus-operator-5d8b7c9f4-x2k7p   2/2     Running   0          3h
prometheus-user-workload-0            6/6     Running   0          3h
prometheus-user-workload-1            6/6     Running   0          3h
thanos-ruler-user-workload-0          4/4     Running   0          3h
thanos-ruler-user-workload-1          4/4     Running   0          3h
NAME                        CREATED AT
classroom-monitoring-edit   2026-12-10T16:02:11Z
</pre>

Note
<pre>
- No pods, or classroom-monitoring-edit NotFound: run the two ADMIN sections of the
  Monitoring with Prometheus lab first
</pre>

#### ADMIN - enable Alertmanager for user-defined projects
By default, alerts from user projects go to the platform Alertmanager, and projects cannot add
their own receivers. This ConfigMap starts a separate Alertmanager for user projects, and lets each
project route its alerts with an AlertmanagerConfig
```
UWM=openshift-user-workload-monitoring
oc -n $UWM get configmap user-workload-monitoring-config -o jsonpath='{.data.config\.yaml}'
```

Expected output
<pre>
(no output: the ConfigMap is empty)
</pre>

Note
<pre>
- Once monitoring for user-defined projects is on, the cluster monitoring operator creates this
  ConfigMap with no data, so oc create would answer AlreadyExists: use oc apply
- Prints settings (for example retention or alertmanager lines)? Do not apply over them: run
  oc -n openshift-user-workload-monitoring edit configmap user-workload-monitoring-config
  and add the alertmanager block of admin/user-workload-monitoring-config.yaml under config.yaml: |
  Then go on with the until line below
- Error NotFound: oc apply creates the ConfigMap
</pre>

Empty or NotFound: apply the file, and wait for the Alertmanager pods
```
oc apply -f admin/user-workload-monitoring-config.yaml
until oc -n $UWM get pod alertmanager-user-workload-0 >/dev/null 2>&1; do sleep 10; done
oc -n $UWM wait --for=condition=Ready pod --all --timeout=300s
oc -n $UWM get pods -l app.kubernetes.io/name=alertmanager
```

Expected output
<pre>
Warning: resource configmaps/user-workload-monitoring-config is missing the
kubectl.kubernetes.io/last-applied-configuration annotation ... patched automatically.
configmap/user-workload-monitoring-config configured
pod/alertmanager-user-workload-0 condition met
pod/alertmanager-user-workload-1 condition met
pod/prometheus-operator-5d8b7c9f4-x2k7p condition met
...
NAME                           READY   STATUS    RESTARTS   AGE
alertmanager-user-workload-0   6/6     Running   0          70s
alertmanager-user-workload-1   6/6     Running   0          70s
</pre>

Note
<pre>
- The warning is normal: the operator created the ConfigMap without oc apply
- enabled: true starts alertmanager-user-workload. enableAlertmanagerConfig: true makes it read
  the AlertmanagerConfig objects of user projects
- Silences live in this Alertmanager. Without a persistent volume they are lost when its pods
  restart. Fine for class
</pre>

#### Troubleshooting
<pre>
- No alertmanager-user-workload-0 and alertmanager-user-workload-1 pods after 5 minutes? Check
  that the ConfigMap now holds the alertmanager block, apply the file again if it does not, and
  read the last lines of the monitoring operator's log
</pre>

```
oc -n $UWM get configmap user-workload-monitoring-config -o jsonpath='{.data.config\.yaml}'
oc apply -f admin/user-workload-monitoring-config.yaml
oc -n openshift-monitoring logs deploy/cluster-monitoring-operator \
    -c cluster-monitoring-operator | tail -20
```

#### ADMIN - let trainees route alerts in their own projects
Creating an AlertmanagerConfig needs the alert-routing-edit role. OpenShift binds it per project,
but each trainee's project jegan is created and deleted in every lab. So add the same rights to
the admin role, which every project creator gets
```
oc apply -f admin/alert-routing-for-project-admins.yaml
oc get clusterrole alert-routing-edit
oc get clusterrole admin -o yaml | grep -B3 -A3 alertmanagerconfigs
```

Expected output
<pre>
clusterrole.rbac.authorization.k8s.io/classroom-alert-routing-edit created
NAME                 CREATED AT
alert-routing-edit   2026-06-02T10:14:51Z
- apiGroups:
  - monitoring.coreos.com
  resources:
  - alertmanagerconfigs
  verbs:
  - create
  ...
</pre>

Note
<pre>
- The documented way binds the role per project, once the project exists:
  oc adm policy add-role-to-user alert-routing-edit jegan -n jegan
  Use it for long-lived projects such as jegan-booknook-dev
- Silences and the alert APIs in Steps 1 to 3 check the PrometheusRule rights in the project,
  which classroom-monitoring-edit (Monitoring lab) already adds to admin
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the Monitoring app plus AlertWebhookController.java)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

Build, deploy and expose the app. Deploy the same image a second time as alert-sink: Step 4
sends notifications to it
```
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc new-app --image-stream=hello-microservice:latest --name=alert-sink
oc rollout status deploy/hello-microservice
oc rollout status deploy/alert-sink
oc expose svc/hello-microservice --port=8080
curl -s http://hello-microservice-jegan.apps.ocp4.palmeto.org/greet?lang=fr
```

Expected output
<pre>
...
Push successful
...
deployment "hello-microservice" successfully rolled out
deployment "alert-sink" successfully rolled out
route.route.openshift.io/hello-microservice exposed
Bonjour
</pre>

Let Prometheus scrape the app, as in the Monitoring lab: the alerts are written on its metrics
```
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
oc apply -f openshift/hello-metrics-service.yaml
oc apply -f openshift/hello-servicemonitor.yaml
```

Expected output
<pre>
service/hello-metrics created
servicemonitor.monitoring.coreos.com/hello-microservice created
</pre>

Note
<pre>
- alert-sink runs the same image but gets no traffic and no ServiceMonitor: the Service
  hello-metrics selects only deployment=hello-microservice
</pre>

#### 1. PrometheusRule
A PrometheusRule holds alerting rules: a PromQL expression, how long it must stay true (for),
labels such as severity, and annotations with the text people read
```
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
cat openshift/hello-alerts.yaml
oc apply -f openshift/hello-alerts.yaml
oc get prometheusrule
```

Expected output
<pre>
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: hello-alerts
spec:
  groups:
  - name: hello-microservice
    rules:
    - alert: HelloUnknownLanguage
      expr: sum(increase(hello_greetings_total{lang="other"}[2m])) > 5
      for: 1m
      labels:
        severity: warning
      annotations:
        summary: "{{ $value | humanize }} greetings in an unknown language in 2 minutes"
        description: "Someone asks /greet for a language the app does not speak."
    - alert: HelloMicroserviceDown
      expr: absent(up{job="hello-metrics"} == 1)
      for: 1m
      labels:
        severity: critical
      annotations:
        summary: "No hello-microservice pod is scraped"
        description: "Prometheus has no healthy target for the Service hello-metrics."
prometheusrule.monitoring.coreos.com/hello-alerts created
NAME           AGE
hello-alerts   1s
</pre>

Ask Thanos Querier for the rules of your project. Port 9093 serves rules and alerts for one project
```
AUTH="Authorization: Bearer $(oc whoami -t)"
RULES=https://thanos-querier.openshift-monitoring.svc:9093/api/v1
sleep 30
oc exec deploy/hello-microservice -- curl -sk -G "$RULES/rules" -H "$AUTH" -d namespace=jegan \
    | jq -c '.data.groups[].rules[] | [.name, .health, .state]'
```

Expected output
<pre>
["HelloUnknownLanguage","ok","inactive"]
["HelloMicroserviceDown","ok","inactive"]
</pre>

Note
<pre>
- Keep this terminal: AUTH and RULES are used again in Steps 2 to 4
- health ok: the expression is valid and returns no error. state: inactive, pending or firing
- OpenShift adds namespace="jegan" to every selector in the rule, so it sees only your project
- The rule is evaluated by Thanos Ruler in openshift-user-workload-monitoring. Add the label
  openshift.io/prometheus-rule-evaluation-scope: leaf-prometheus to the PrometheusRule to have
  the user workload Prometheus evaluate it instead (faster, but your project's metrics only)
- {{ $value }} is the value of the expression when the alert fires. humanize rounds it
- oc apply checks the PromQL: a typo answers "admission webhook ... denied the request"
</pre>

#### 2. Creating Application Alerts
hello_greetings_total{lang="other"} counts greetings in languages the app does not speak.
Ask for German once a second in the background, for 10 minutes
```
URL=http://hello-microservice-jegan.apps.ocp4.palmeto.org
for i in $(seq 600); do curl -s "$URL/greet?lang=de"; sleep 1; done > /dev/null &
sleep 45
oc exec deploy/hello-microservice -- curl -sk -G "$RULES/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.data.alerts[] | [.labels.alertname, .state, .value]'
```

Expected output
<pre>
[1] 61523
["HelloUnknownLanguage","pending","3.6e+01"]
</pre>

The expression is true, but for: 1m makes the alert wait. Check again after a minute and a half
```
sleep 90
oc exec deploy/hello-microservice -- curl -sk -G "$RULES/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.data.alerts[] | [.labels.alertname, .state, .annotations.summary]'
```

Expected output
<pre>
["HelloUnknownLanguage","firing","120 greetings in an unknown language in 2 minutes"]
</pre>

Note
<pre>
- inactive -> pending (expression true) -> firing (still true after for: 1m) -> inactive again
  when the expression turns false. A short spike that ends before 1m never fires
- Keep the loop running: Steps 3 and 4 need the alert firing
- The same query on port 9092 also works: ALERTS{alertname="HelloUnknownLanguage"} is a metric
  with an alertstate label
- Good application alerts describe what users feel (errors, slowness, unknown input), not CPU
</pre>

#### 3. Viewing and Silencing Alerts
Firing alerts go to Alertmanager. Its port 9092 serves the alerts and silences of one project
```
AM=https://alertmanager-user-workload.openshift-user-workload-monitoring.svc:9092/api/v2
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state, .startsAt]'
```

Expected output
<pre>
["HelloUnknownLanguage","active","2026-12-11T09:14:05.123Z"]
</pre>

A silence mutes the notifications for alerts that match its labels, for a set time. Create one
for 30 minutes
```
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
END=$(date -u -d '+30 minutes' +%Y-%m-%dT%H:%M:%SZ)
BODY=$(jq -n --arg s "$NOW" --arg e "$END" '{startsAt: $s, endsAt: $e, createdBy: "jegan",
    comment: "German is coming in release 2", matchers: [{name: "alertname",
    value: "HelloUnknownLanguage", isRegex: false, isEqual: true}]}')
oc exec deploy/hello-microservice -- curl -sk -X POST "$AM/silences?namespace=jegan" \
    -H "$AUTH" -H 'Content-Type: application/json' -d "$BODY"
```

Expected output
<pre>
{"silenceID":"6f1c2a4e-8b0d-4e2f-9c1a-3d5b7e9f0a12"}
</pre>

The alert still fires in Prometheus, but Alertmanager marks it suppressed
```
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state, .status.silencedBy]'
oc exec deploy/hello-microservice -- curl -sk -G "$AM/silences" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.id, .status.state, .comment, .matchers[].value]'
```

Expected output
<pre>
["HelloUnknownLanguage","suppressed",["6f1c2a4e-8b0d-4e2f-9c1a-3d5b7e9f0a12"]]
["6f1c2a4e-8b0d-4e2f-9c1a-3d5b7e9f0a12","active","German is coming in release 2",
"HelloUnknownLanguage","jegan"]
</pre>

Expire the silence: the alert is active again
```
ID=$(oc exec deploy/hello-microservice -- curl -sk -G "$AM/silences" -H "$AUTH" \
    -d namespace=jegan | jq -r '.[] | select(.status.state == "active") | .id')
oc exec deploy/hello-microservice -- curl -sk -X DELETE "$AM/silence/$ID?namespace=jegan" \
    -H "$AUTH"
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state]'
```

Expected output
<pre>
["HelloUnknownLanguage","active"]
</pre>

Now the same in the web console. Open https://console-openshift-console.apps.ocp4.palmeto.org and
log in as jegan
<pre>
1. Observe > Alerting > Alerts. Choose Project: jegan at the top. Clear the filter, or set
   Source: User. HelloUnknownLanguage shows State Firing, Severity Warning
2. Click HelloUnknownLanguage: the alert details show the graph of the expression, the labels
   and the summary. Click the rule name to see the PrometheusRule behind it
3. Alerting rules tab: both rules. HelloMicroserviceDown is Inactive
4. Back on Alerts, open the menu (three dots) at the end of the HelloUnknownLanguage row and
   choose Silence alert. The matchers alertname and namespace are filled in. Set Duration 1h,
   Comment "Console test", click Silence
5. The Silences tab lists the silence as Active, and the Alerts tab shows the alert as Silenced
6. On the Silences tab select the silence and click Expire 1 silence (or Actions > Expire
   silence on its details page). Its state turns Expired, and the alert shows Firing again
</pre>

Note
<pre>
- Keep AM: Step 4 uses it again
- Firing is a Prometheus state. active, suppressed are Alertmanager states: a silenced alert still
  fires, only its notifications stop
- The silence gets a namespace="jegan" matcher added: you can silence only your own alerts
- Expiring deactivates a silence for good. You cannot delete it. Alertmanager removes expired
  silences after 120 hours
- To silence planned work in advance, create the silence with a startsAt in the future, or use
  Create silence on the Silences tab
- If your console shows Observe with tabs (Dashboards, Metrics, Alerts, Silences, Events), it is
  the Developer view: the Alerts and Silences tabs work the same way
</pre>

#### 4. Alertmanager Overview
Alertmanager receives firing alerts, groups them, drops duplicates and silenced ones, and sends one
notification per group to a receiver (webhook, email, Slack, PagerDuty). An AlertmanagerConfig in
your project adds a route and a receiver for your project's alerts only
<pre>
PrometheusRule --> Thanos Ruler --> Alertmanager --> route --> receiver --> webhook
  (rules)          (evaluates)     (group, silence,   (match    (alert-sink pod,
                                    inhibit, repeat)  labels)    POST /alerts)
</pre>
```
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
cat openshift/hello-alertmanagerconfig.yaml
sed "s/PROJECT/$(oc project -q)/" openshift/hello-alertmanagerconfig.yaml | oc apply -f -
oc get alertmanagerconfig
```

Expected output
<pre>
apiVersion: monitoring.coreos.com/v1beta1
kind: AlertmanagerConfig
metadata:
  name: hello-routing
spec:
  route:
    receiver: alert-sink
    groupBy: [alertname]
    groupWait: 10s
    groupInterval: 30s
    repeatInterval: 5m
  receivers:
  - name: alert-sink
    webhookConfigs:
    - url: http://alert-sink.PROJECT.svc:8080/alerts
      sendResolved: true
alertmanagerconfig.monitoring.coreos.com/hello-routing created
NAME            AGE
hello-routing   1s
</pre>

Alertmanager reloads its configuration within a minute or two. Then the firing alert arrives at
alert-sink, and Alertmanager lists the new receiver
```
sleep 90
oc logs deploy/alert-sink | grep ALERT
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state, .receivers[].name]'
```

Expected output
<pre>
... c.e.springboot.AlertWebhookController : ALERT firing HelloUnknownLanguage severity=warning
summary=120 greetings in an unknown language in 2 minutes
["HelloUnknownLanguage","active","jegan/hello-routing/alert-sink"]
</pre>

Stop the German traffic. When the expression turns false, Alertmanager sends a resolved notification
```
kill %1
sleep 180
oc logs deploy/alert-sink | grep ALERT
```

Expected output
<pre>
... ALERT firing HelloUnknownLanguage severity=warning summary=120 greetings in an unknown ...
... ALERT resolved HelloUnknownLanguage severity=warning summary=120 greetings in an unknown ...
</pre>

Now a critical alert: stop the app. Prometheus has no target left, so HelloMicroserviceDown fires.
Start it again to resolve it
```
oc scale deploy/hello-microservice --replicas=0
sleep 150
oc logs deploy/alert-sink | grep 'ALERT.*HelloMicroserviceDown'
oc scale deploy/hello-microservice --replicas=1
oc rollout status deploy/hello-microservice
sleep 90
oc logs deploy/alert-sink | grep 'ALERT.*HelloMicroserviceDown'
```

Expected output
<pre>
... ALERT firing HelloMicroserviceDown severity=critical summary=No hello-microservice pod is scraped
deployment.apps/hello-microservice scaled
deployment "hello-microservice" successfully rolled out
... ALERT firing HelloMicroserviceDown severity=critical summary=No hello-microservice pod is scraped
... ALERT resolved HelloMicroserviceDown severity=critical summary=No hello-microservice pod is ...
</pre>

Note
<pre>
- Route fields: groupBy puts alerts with the same alertname in one notification. groupWait waits
  10s for more alerts of a new group. groupInterval waits 30s before sending changes to a group.
  repeatInterval sends a still-firing group again every 5m
- OpenShift adds the matcher namespace="jegan" to your route: an AlertmanagerConfig only ever
  sees its own project's alerts. Use matchers (for example severity=critical) for sub-routes
- The receiver name in Alertmanager is project/AlertmanagerConfig/receiver
- The URL needs the project in the host name (alert-sink.jegan.svc): Alertmanager runs in
  openshift-user-workload-monitoring. sed puts your project name in for PROJECT
- Inhibition rules (inhibitRules) mute one alert while another fires, for example all warnings
  while HelloMicroserviceDown fires
- Email, Slack and PagerDuty receivers take their passwords and keys from a Secret in your project
- A silenced alert sends no notification: silence HelloUnknownLanguage again (Step 3), restart
  the loop, and alert-sink logs nothing new
</pre>

#### ADMIN - trainer demo: amtool
amtool is the Alertmanager command line, inside the Alertmanager pod. Run it while an alert fires
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
AMPOD="-n openshift-user-workload-monitoring alertmanager-user-workload-0 -c alertmanager"
oc exec $AMPOD -- amtool --alertmanager.url=http://localhost:9093 alert query namespace=jegan
oc exec $AMPOD -- amtool --alertmanager.url=http://localhost:9093 silence query namespace=jegan
oc exec $AMPOD -- amtool --alertmanager.url=http://localhost:9093 config routes
```

Expected output
<pre>
Alertname             Starts At                Summary                                       State
HelloUnknownLanguage  2026-12-11 09:14:05 UTC  120 greetings in an unknown language in ...  active
ID                                    Matchers                                     Ends At ...
Routing tree:
└── default-route  receiver: Default
    └── {namespace="jegan"}  continue: true  receiver: jegan/hello-routing/alert-sink
</pre>

Note
<pre>
- amtool silence add alertname=HelloUnknownLanguage namespace=jegan --duration=30m
  --comment="Planned work" creates a silence from the command line
- amtool talks to the Alertmanager API on localhost:9093 inside the pod, with no project limit:
  it sees every project's alerts. Trainees use the per-project API of Step 3 instead
</pre>

#### Clean up
```
kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

## Lab - Grafana

Note
<pre>
- Replace jegan with your Linux user everywhere, including the Route hosts ...-jegan.apps...
- Lab files: ~/openshift-dec-2026/Day5/Grafana-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class.
  Trainees skip them
- The app is the one from the Alerts lab, unchanged. The dashboards use its metrics:
  hello_greetings_total, hello_work_seconds and http_server_requests_seconds
- YAML files are in openshift/, the dashboard file to import is in dashboards/
</pre>

Topics
<pre>
1. Grafana Operator                         -> a Grafana instance hello-grafana in your project
2. Connecting Grafana to OpenShift Monitoring -> data source on Thanos Querier, your project only
3. Importing Dashboards                     -> JVM (Micrometer) by grafana.com ID, a JSON file
4. Creating Custom Dashboards               -> Hello microservice dashboard as code, in a folder
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - check monitoring for user-defined projects
Grafana reads the metrics of the Monitoring with Prometheus lab. Its ADMIN steps must be done:
the user workload Prometheus runs, and ServiceMonitor rights are part of admin
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Grafana-hello-microservice-code/openshift
oc -n openshift-user-workload-monitoring get pods
oc get clusterrole classroom-monitoring-edit
```

Expected output
<pre>
NAME                                  READY   STATUS    RESTARTS   AGE
prometheus-operator-5d8b7c9f4-x2k7p   2/2     Running   0          3h
prometheus-user-workload-0            6/6     Running   0          3h
prometheus-user-workload-1            6/6     Running   0          3h
thanos-ruler-user-workload-0          4/4     Running   0          3h
thanos-ruler-user-workload-1          4/4     Running   0          3h
NAME                        CREATED AT
classroom-monitoring-edit   2026-12-10T16:02:11Z
</pre>

Note
<pre>
- No pods, or classroom-monitoring-edit NotFound: run the two ADMIN sections of the
  Monitoring with Prometheus lab first (admin/monitoring-for-project-admins.yaml is here too)
- alertmanager-user-workload pods are also listed if the Alerts lab setup is done. Not needed here
</pre>

#### ADMIN - install the Grafana Operator from OperatorHub
The Grafana Operator is a community operator. Installed once for all namespaces, it runs in
openshift-operators and creates Grafana instances in any project that asks for one
```
oc get packagemanifest grafana-operator -n openshift-marketplace
oc apply -f admin/grafana-operator-subscription.yaml
OPS=openshift-operators
until oc -n $OPS get sub grafana-operator -o jsonpath='{.status.installedCSV}' | grep -q .; do
    sleep 5; done
CSV=$(oc -n $OPS get sub grafana-operator -o jsonpath='{.status.installedCSV}')
oc -n $OPS wait --for=jsonpath='{.status.phase}'=Succeeded csv/$CSV --timeout=300s
oc -n $OPS get pods | grep grafana
oc api-resources --api-group=grafana.integreatly.org | head -8
```

Expected output
<pre>
NAME               CATALOG               AGE
grafana-operator   Community Operators   12d
subscription.operators.coreos.com/grafana-operator created
clusterserviceversion.operators.coreos.com/grafana-operator.v5.26.0 condition met
grafana-operator-controller-manager-v5-7c9d8b6f5-q4w2z   1/1     Running   0          45s
NAME                            SHORTNAMES   APIVERSION                        NAMESPACED   KIND
grafanaalertrulegroups                       grafana.integreatly.org/v1beta1   true         ...
grafanacontactpoints                         grafana.integreatly.org/v1beta1   true         ...
grafanadashboards                            grafana.integreatly.org/v1beta1   true         ...
grafanadatasources                           grafana.integreatly.org/v1beta1   true         ...
grafanafolders                               grafana.integreatly.org/v1beta1   true         ...
grafanalibrarypanels                         grafana.integreatly.org/v1beta1   true         ...
grafanamanifests                             grafana.integreatly.org/v1beta1   true         ...
</pre>

Note
<pre>
- The same in the web console: Operators > OperatorHub (newer consoles: Ecosystem > Software
  Catalog), search Grafana Operator, choose the Community one, Install. Update channel v5,
  Installation mode All namespaces on the cluster, Installed Namespace openshift-operators
- I used version 5.26.0, the newest in the catalog in December 2026. Yours may be newer
- The operator needs internet access for two things: the Grafana image (docker.io/grafana/grafana)
  and dashboards imported by grafana.com ID (Step 3a). Without it, use a mirror for the image
  and skip Step 3a: Step 3b imports from a file
</pre>

#### ADMIN - let trainees create Grafana objects in their own projects
Each trainee's project jegan is created and deleted in every lab. Add the Grafana Operator
resources to the admin role, which every project creator gets
```
oc apply -f admin/grafana-for-project-admins.yaml
oc get clusterrole admin -o yaml | grep -B2 -A6 'grafana.integreatly.org$'
```

Expected output
<pre>
clusterrole.rbac.authorization.k8s.io/classroom-grafana-edit created
- apiGroups:
  - grafana.integreatly.org
  resources:
  - grafanas
  - grafanadatasources
  - grafanadashboards
  - grafanafolders
  verbs:
  ...
</pre>

Note
<pre>
- OLM may already add similar roles (grafanas.grafana.integreatly.org-v1beta1-admin and so on).
  This ClusterRole makes sure, and covers only the four kinds the lab uses
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the app of the Alerts lab, no new code)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day5/Grafana-hello-microservice-code/solution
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
curl -s http://hello-microservice-jegan.apps.ocp4.palmeto.org/greet?lang=fr
```

Expected output
<pre>
...
Push successful
...
deployment.apps/hello-microservice scaled
deployment "hello-microservice" successfully rolled out
route.route.openshift.io/hello-microservice exposed
Bonjour
</pre>

Let Prometheus scrape the app, as in the Monitoring lab. Then send traffic in the background for
about 30 minutes, so the dashboards have something to show
```
cd ~/openshift-dec-2026/Day5/Grafana-hello-microservice-code
oc apply -f openshift/hello-metrics-service.yaml
oc apply -f openshift/hello-servicemonitor.yaml
URL=http://hello-microservice-jegan.apps.ocp4.palmeto.org
for i in $(seq 1500); do curl -s "$URL/greet?lang=$(shuf -n1 -e en en fr es de)"
    curl -s "$URL/work"; sleep 1; done > /dev/null &
```

Expected output
<pre>
service/hello-metrics created
servicemonitor.monitoring.coreos.com/hello-microservice created
[1] 48213
</pre>

Note
<pre>
- Keep this terminal open: the loop runs in it. de counts as lang="other" (unknown language)
- Each round greets once (en twice as often as fr, es, de) and calls /work once (50-500 ms)
</pre>

#### 1. Grafana Operator
The operator watches Grafana objects. For each one it creates a Grafana Deployment, a Service,
a Route and a Secret with the admin password. Check your rights, then ask for a Grafana
```
oc auth can-i create grafanas.grafana.integreatly.org
cd ~/openshift-dec-2026/Day5/Grafana-hello-microservice-code
cat openshift/hello-grafana.yaml
oc apply -f openshift/hello-grafana.yaml
S='{.status.stage}/{.status.stageStatus}'
G=grafanas.grafana.integreatly.org/hello-grafana
until [ "$(oc get $G -o jsonpath="$S")" = complete/success ]; do sleep 5; done
oc rollout status deploy/hello-grafana-deployment
oc get grafanas.grafana.integreatly.org
oc get deploy,svc,route,secret -l app.kubernetes.io/managed-by=grafana-operator
```

Expected output
<pre>
yes
apiVersion: grafana.integreatly.org/v1beta1
kind: Grafana
metadata:
  name: hello-grafana
  labels:
    dashboards: hello          # datasources and dashboards select this Grafana by this label
spec:
  config:
    log:
      mode: console
    auth:
      disable_login_form: "false"
    plugins:
      preinstall_auto_update: "false"   # keep the plugins in the image (Prometheus too)
  route:                       # the operator creates the Route hello-grafana-route
    spec:
      tls:
        termination: edge
        insecureEdgeTerminationPolicy: Redirect
grafana.grafana.integreatly.org/hello-grafana created
deployment "hello-grafana-deployment" successfully rolled out
NAME            VERSION   STAGE      STAGE STATUS   AGE
hello-grafana   13.2.4    complete   success        52s
NAME                                       READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/hello-grafana-deployment   1/1     1            1           50s
NAME                            TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)    AGE
service/hello-grafana-service   ClusterIP   172.30.88.142   &lt;none&gt;        3000/TCP   51s
NAME                                           HOST/PORT                                      ...
route.route.openshift.io/hello-grafana-route   hello-grafana-route-jegan.apps.ocp4.palmeto.org ...
NAME                                     TYPE     DATA   AGE
secret/hello-grafana-admin-credentials   Opaque   2      52s
</pre>

Read the admin password from the Secret, and check that Grafana answers on its Route
```
GRAFANA=https://$(oc get route hello-grafana-route -o jsonpath='{.spec.host}')
PASS=$(oc get secret hello-grafana-admin-credentials \
    -o jsonpath='{.data.GF_SECURITY_ADMIN_PASSWORD}' | base64 -d)
echo $GRAFANA admin $PASS
curl -sk "$GRAFANA/api/health"
```

Expected output
<pre>
https://hello-grafana-route-jegan.apps.ocp4.palmeto.org admin Xk3pQ9rT2m
{
  "database": "ok",
  "version": "13.2.4",
  "commit": "..."
}
</pre>

Open the GRAFANA address in a browser and log in as admin with that password. Home shows an
empty Grafana: no data source, no dashboards yet

Note
<pre>
- Keep this terminal: GRAFANA and PASS are used again in Steps 2 to 4
- Always use the full resource names (grafanas.grafana.integreatly.org and so on): with External
  Secrets installed (Vault lab), oc get grafana means its Grafana generator, not this Grafana
- Since Grafana 13.2 Prometheus is a plugin that ships in the image, and Grafana tries to update
  it from grafana.com at every start. The operator runs Grafana on a read-only file system, and
  that update can leave Prometheus unregistered: the data source then answers "Plugin not
  registered". preinstall_auto_update: "false" keeps the plugins of the image
- The label dashboards: hello is how the other Grafana objects find this instance: each has
  instanceSelector matchLabels dashboards: hello
- The operator owns the Deployment: change Grafana through the Grafana object, not with oc edit
  deploy. For example spec.config holds grafana.ini settings, section by section
- No volume: Grafana keeps its database in the pod. Whatever you click together in the UI is
  lost when the pod restarts. Steps 2 to 4 keep everything in YAML, so the operator puts it back
- The password is random. To set your own, add security: admin_user, admin_password under
  spec.config (never in a file you commit)
</pre>

#### 2. Connecting Grafana to OpenShift Monitoring
Grafana reads metrics from Thanos Querier, the query front end of OpenShift monitoring. Its port
9092 answers for one project only: the caller needs the view role there, and every query gets
namespace="jegan" added. Give Grafana its own service account with view in your project
```
oc create sa grafana-reader
oc policy add-role-to-user view -z grafana-reader
oc apply -f openshift/grafana-reader-token.yaml
until oc get secret grafana-reader-token -o jsonpath='{.data.token}' | grep -q .; do
    sleep 2; done
```

Expected output
<pre>
serviceaccount/grafana-reader created
clusterrole.rbac.authorization.k8s.io/view added: "grafana-reader"
secret/grafana-reader-token created
</pre>

The GrafanaDatasource puts the token in the Authorization header and the project name in every
query. sed puts your project name in for PROJECT
```
cat openshift/hello-datasource.yaml
sed "s/PROJECT/$(oc project -q)/" openshift/hello-datasource.yaml | oc apply -f -
sleep 10
oc get grafanadatasources.grafana.integreatly.org
curl -sk -u "admin:$PASS" "$GRAFANA/api/datasources/uid/openshift-monitoring/health"
```

Expected output
<pre>
apiVersion: grafana.integreatly.org/v1beta1
kind: GrafanaDatasource
metadata:
  name: openshift-monitoring
spec:
  uid: openshift-monitoring
  instanceSelector:
    matchLabels:
      dashboards: hello
  valuesFrom:                  # put the token of the Secret into ${token} below
  - targetPath: secureJsonData.httpHeaderValue1
    valueFrom:
      secretKeyRef:
        name: grafana-reader-token
        key: token
  datasource:
    name: OpenShift Monitoring
    type: prometheus
    access: proxy
    url: https://thanos-querier.openshift-monitoring.svc:9092
    isDefault: true
    jsonData:
      httpMethod: GET                           # port 9092 answers GET only
      httpHeaderName1: Authorization
      customQueryParameters: namespace=PROJECT  # sed puts your project name here
      tlsSkipVerify: true
      timeInterval: 15s                         # the ServiceMonitor scrape interval
    secureJsonData:
      httpHeaderValue1: "Bearer ${token}"
grafanadatasource.grafana.integreatly.org/openshift-monitoring created
NAME                   NO MATCHING INSTANCES   LAST RESYNC   AGE
openshift-monitoring                           9s            10s
{"message":"Successfully queried the Prometheus API.","status":"OK"}
</pre>

Ask a PromQL query through Grafana's data source proxy. It sends the token, but not the
namespace parameter, so add it yourself. Then try another project
```
DS=$GRAFANA/api/datasources/proxy/uid/openshift-monitoring/api/v1/query
curl -sk -u "admin:$PASS" -G "$DS" -d namespace=jegan \
    --data-urlencode 'query=sum by (lang) (hello_greetings_total)' \
    | jq -c '.data.result[] | [.metric.lang, .value[1]]'
curl -sk -u "admin:$PASS" -G "$DS" -d namespace=openshift-monitoring \
    --data-urlencode 'query=up' -o /dev/null -w '%{http_code}\n'
```

Expected output
<pre>
["en","412"]
["es","198"]
["fr","205"]
["other","201"]
403
</pre>

Now in the browser: Explore (left menu), data source OpenShift Monitoring, switch the query
editor to Code, enter sum by (lang) (rate(hello_greetings_total[1m])) and click Run query. A graph
with one line per language. Try up: only the two hello-microservice pods come back

Note
<pre>
- Keep DS: Step 3 uses it again
- 403: grafana-reader has no view role in openshift-monitoring. Port 9092 checks the project
  first, then adds namespace="jegan" to every metric selector, so you only ever see your project
- Port 9091 of the same Service answers for all projects, but needs the cluster-monitoring-view
  role. Only a cluster-admin can grant it. Port 9092 works with rights you already have
- tlsSkipVerify: the Service certificate comes from the OpenShift service CA, which Grafana does
  not trust by default. Fine for class. In production, mount the service CA bundle instead
- The token in the Secret does not expire. It stops working when the Secret, the service account
  or the project is deleted
- The data source has the console's metrics. The OpenShift console graphs (Observe > Metrics) use
  the same Thanos Querier
</pre>

#### 3. Importing Dashboards
A GrafanaDashboard can take the dashboard JSON from grafana.com by ID, from a URL, from a
ConfigMap, or inline. Dashboards shared on grafana.com ask for a data source as an input
(DS_PROMETHEUS). The datasources list maps that input to your data source

3a. JVM (Micrometer), dashboard 4701 on grafana.com. The operator downloads it
```
cat openshift/jvm-dashboard.yaml
oc apply -f openshift/jvm-dashboard.yaml
sleep 20
oc get grafanadashboards.grafana.integreatly.org
```

Expected output
<pre>
# Import "JVM (Micrometer)" from grafana.com by its ID. The operator downloads it.
apiVersion: grafana.integreatly.org/v1beta1
kind: GrafanaDashboard
metadata:
  name: jvm-micrometer
spec:
  instanceSelector:
    matchLabels:
      dashboards: hello
  grafanaCom:
    id: 4701
  datasources:                 # the dashboard asks for DS_PROMETHEUS: give it ours
  - inputName: DS_PROMETHEUS
    datasourceName: OpenShift Monitoring
grafanadashboard.grafana.integreatly.org/jvm-micrometer created
NAME             NO MATCHING INSTANCES   LAST RESYNC   AGE
jvm-micrometer                           18s           20s
</pre>

3b. Spring Boot HTTP, from a JSON file. Put the file in a ConfigMap, then point a
GrafanaDashboard at it. No internet needed
```
jq '{title, inputs: [.__inputs[].name], panels: [.panels[].title]}' \
    dashboards/spring-boot-http.json
oc create configmap spring-boot-http --from-file=dashboards/spring-boot-http.json
oc apply -f openshift/http-dashboard.yaml
sleep 20
oc get grafanadashboards.grafana.integreatly.org
curl -sk -u "admin:$PASS" "$GRAFANA/api/search?type=dash-db" | jq -r '.[].title'
```

Expected output
<pre>
{
  "title": "Spring Boot HTTP",
  "inputs": [
    "DS_PROMETHEUS"
  ],
  "panels": [
    "Requests per second by URI",
    "p95 latency by URI",
    "Responses by status",
    "Server errors (5xx)"
  ]
}
configmap/spring-boot-http created
grafanadashboard.grafana.integreatly.org/spring-boot-http created
NAME               NO MATCHING INSTANCES   LAST RESYNC   AGE
jvm-micrometer                             58s           60s
spring-boot-http                           18s           20s
JVM (Micrometer)
Spring Boot HTTP
</pre>

In the browser: Dashboards
<pre>
1. JVM (Micrometer): choose Application hello-microservice at the top. Instance lists your two
   pods (IP:8081). Panels show heap and non-heap memory, GC pauses, threads, classes loaded
2. Spring Boot HTTP: Requests per second by URI shows /greet and /work, about one per second
   each. p95 latency by URI shows /work near 0.5 s, /greet in milliseconds
</pre>

Note
<pre>
- The JVM dashboard works with no change because the app adds application=hello-microservice
  to every metric (management.metrics.tags.application in application.yaml)
- NO MATCHING INSTANCES true: the instanceSelector labels do not match the Grafana object
- Panels say "Datasource ${DS_PROMETHEUS} was not found": the inputName does not match the
  name in the file's __inputs. Fix the datasources list
- 3a needs internet from the operator pod. If it fails,
  oc describe grafanadashboards.grafana.integreatly.org jvm-micrometer
  shows the download error. 3b is the offline way
- grafanaCom takes revision: too, to pin one version. Without it you get the latest
- Import by hand in the UI also works: Dashboards > New > Import, enter 4701 or upload the file,
  choose the data source. But such a dashboard lives only in the pod's database (Step 1 note)
</pre>

#### 4. Creating Custom Dashboards
Build your own dashboard on the lab's metrics, as code: a GrafanaFolder, and a GrafanaDashboard
with the dashboard JSON inline. It references the data source by its uid openshift-monitoring
```
oc apply -f openshift/hello-folder.yaml
oc apply -f openshift/hello-dashboard.yaml
sleep 20
oc get grafanafolders.grafana.integreatly.org
oc get grafanadashboards.grafana.integreatly.org
oc get grafanadashboards.grafana.integreatly.org hello-microservice \
    -o jsonpath='{.spec.json}' \
    | jq -r '.templating.list[].name, (.panels[] | "\(.type)\t\(.title)")'
```

Expected output
<pre>
grafanafolder.grafana.integreatly.org/hello-folder created
grafanadashboard.grafana.integreatly.org/hello-microservice created
NAME           NO MATCHING INSTANCES   LAST RESYNC   AGE
hello-folder                           19s           20s
NAME                 NO MATCHING INSTANCES   LAST RESYNC   AGE
hello-microservice                           18s           20s
jvm-micrometer                               2m            2m
spring-boot-http                             1m            1m
lang
timeseries      Greetings per second by language
bargauge        Greetings in the last 15 minutes
stat    /work p95
stat    /work calls per second
stat    Pods scraped
</pre>

In the browser: Dashboards > Hello microservice (folder) > Hello microservice
<pre>
1. Five panels: greetings per second by language (en about twice fr, es, other), greetings in
   the last 15 minutes as bars, /work p95 near 0.48 s, about 1 /work call per second, 2 pods
2. Language at the top is a variable (label_values(hello_greetings_total, lang)): pick fr and es
   only. The two greeting panels follow, the /work panels do not use it
3. Hover a panel and press e (or menu > Edit): the query, the visualization and its unit
</pre>

Change the dashboard in the UI and see what the operator does with it
<pre>
1. On the Hello microservice dashboard click Edit, then Add > Visualization
2. Query (Code): sum(increase(hello_greetings_total{lang="other"}[5m])). Visualization: Gauge.
   Title: Unknown languages. Click Back to dashboard, then Save dashboard, Save
3. Wait 30 seconds and reload the page: the new panel is gone. The operator compares the
   dashboard with the YAML every 30s (resyncPeriod) and puts the YAML version back
</pre>

So add the panel to the YAML. hello-dashboard-v2.yaml is the same dashboard with that panel
```
diff openshift/hello-dashboard.yaml openshift/hello-dashboard-v2.yaml | grep '"title"'
oc apply -f openshift/hello-dashboard-v2.yaml
sleep 40
curl -sk -u "admin:$PASS" "$GRAFANA/api/dashboards/uid/hello-microservice" \
    | jq -r '.meta.folderTitle, .dashboard.panels[].title'
```

Expected output
<pre>
>           "title": "Unknown languages, last 5 minutes",
grafanadashboard.grafana.integreatly.org/hello-microservice configured
Hello microservice
Greetings per second by language
Greetings in the last 15 minutes
/work p95
/work calls per second
Pods scraped
Unknown languages, last 5 minutes
</pre>

Reload the dashboard in the browser: the gauge shows the German greetings of the last 5 minutes,
green below 5, orange from 5, red from 50. Then stop the traffic: within 5 minutes it drops to 0
```
kill %1
```

Note
<pre>
- Dashboards as code: keep the YAML in Git next to the app. The operator recreates every
  dashboard after a Grafana restart, and fixes changes made by hand
- To turn a dashboard built in the UI into YAML: Edit > Settings > JSON Model, copy the JSON
  under spec.json: | of a GrafanaDashboard. Remove "id", keep "uid". If the export offers
  Classic or V2 Resource, choose Classic
- Good panels answer one question each: how much traffic, how slow, how many errors, how many
  pods. Put the unit on every panel (reqps, s, percentunit)
- Keep label values few (lang has 4): every value is one more line on the graph
- resyncPeriod: 30s is for class. The default is 10m
- Deleting a GrafanaDashboard deletes the dashboard in Grafana. Deleting the project deletes
  Grafana and everything in it
</pre>

#### Clean up
```
kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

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
- YAML files are in openshift/admin/. They are my setup files: you only read them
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

#### ADMIN - check for a default StorageClass
MinIO, the LokiStack and Tempo (Distributed Tracing lab) ask for PVCs. A PVC stays Pending unless
the cluster has a default StorageClass. Check it before you install anything
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc get storageclass
```

Expected output
<pre>
NAME                  PROVISIONER   RECLAIMPOLICY   VOLUMEBINDINGMODE      ...
STORAGECLASS (default)   ...        Delete          WaitForFirstConsumer   ...
</pre>

Note
<pre>
- One line must end in (default). Classes listed, but none marked: mark one with
  oc patch storageclass NAME -p
  '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
- "No resources found": the cluster has no storage provisioner. Install one first (LVM Storage,
  an NFS provisioner or local-path, for example) and make its class the default. Do not go on
  until this command shows a (default) line
- The Volumes and Sidecar Containers labs (Day 4) need the same default StorageClass
</pre>

#### ADMIN - install the Loki, Logging and Cluster Observability operators
Three operators from the Red Hat catalog. Loki Operator runs the log store, Red Hat OpenShift
Logging runs the collector (Vector), Cluster Observability Operator adds Logs to the console
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day5/Logging-hello-microservice-code/openshift
oc get clusterversion
PM='{.status.defaultChannel}: {.status.channels[*].name}'
oc get packagemanifest loki-operator -n openshift-marketplace -o jsonpath="$PM"; echo
oc get packagemanifest cluster-logging -n openshift-marketplace -o jsonpath="$PM"; echo
CH=$(oc get packagemanifest cluster-logging -n openshift-marketplace \
    -o jsonpath='{.status.defaultChannel}')
echo $CH
sed "s/LOGGING_CHANNEL/$CH/" admin/logging-operators.yaml | oc apply -f -
```

Wait for each operator. The loop prints the Subscription's error, if any, every 10 seconds.
Ctrl+C if it repeats (see the note)
```
FAIL='{.status.conditions[?(@.type=="ResolutionFailed")].message}'
for s in openshift-operators-redhat:loki-operator openshift-logging:cluster-logging \
    openshift-cluster-observability-operator:cluster-observability-operator; do
    NS=${s%:*}; SUB=${s#*:}
    until oc -n $NS get sub $SUB -o jsonpath='{.status.installedCSV}' | grep -q .; do
        oc -n $NS get sub $SUB -o jsonpath="$FAIL"; echo; sleep 10; done; done
oc get csv -n openshift-logging | grep -E 'NAME|loki|logging|observability'
```

Expected output
<pre>
NAME      VERSION   AVAILABLE   PROGRESSING   SINCE   STATUS
version   5.0.3     True        False         3d3h    Cluster version is 5.0.3
alpha: alpha stable-6.6 stable-6.7
stable-6.7: stable-6.6 stable-6.7
stable-6.7
namespace/openshift-operators-redhat created
operatorgroup.operators.coreos.com/loki-operator created
subscription.operators.coreos.com/loki-operator created
namespace/openshift-logging created
operatorgroup.operators.coreos.com/cluster-logging created
subscription.operators.coreos.com/cluster-logging created
namespace/openshift-cluster-observability-operator created
operatorgroup.operators.coreos.com/cluster-observability-operator created
subscription.operators.coreos.com/cluster-observability-operator created
</pre>

Expected output (after 1 to 3 minutes)
<pre>
NAME                                     DISPLAY                          VERSION   ...  PHASE
cluster-logging.v6.7.0                   Red Hat OpenShift Logging        6.7.0     ...  Succeeded
cluster-observability-operator.v1.4.0    Cluster Observability Operator   1.4.0     ...  Succeeded
loki-operator.v6.7.0                     Loki Operator                    6.7.0     ...  Succeeded
</pre>

Note
<pre>
- The same in the web console: Operators > OperatorHub (newer consoles: Ecosystem > Software
  Catalog). Loki Operator: namespace openshift-operators-redhat. Red Hat OpenShift Logging:
  namespace openshift-logging. Cluster Observability Operator: its suggested namespace
- Choose the Red Hat ones (catalog redhat-operators), not the Community Loki Operator
- Loki and Logging must use the same stable-6.x channel. The sed takes the default channel of
  cluster-logging (stable-6.7 on OpenShift 5.0) for both. Do not use loki-operator's alpha channel
- The loop prints "no operators found in channel ...": that channel is not in the catalog. Pick
  one that both lists above show, and patch: oc -n openshift-operators-redhat patch sub
  loki-operator --type=merge -p '{"spec":{"channel":"stable-6.7"}}' (same for cluster-logging
  in openshift-logging)
- Copied CSVs show up in every namespace, so the last command lists all three from one project
</pre>

#### ADMIN - object storage for Loki
Loki keeps log chunks and its index in an S3 bucket, not on a disk. This cluster is on-prem, so
the bucket comes from inside the cluster. Option A: a small MinIO, one pod and one PVC
```
oc apply -f admin/minio.yaml
oc -n minio rollout status deploy/minio --timeout=300s
oc -n minio wait --for=condition=Complete job/create-bucket --timeout=300s
oc -n minio logs job/create-bucket
```

Expected output
<pre>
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
- minio-data stays Pending: no default StorageClass (first ADMIN step)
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

Look at the setup. I gave everyone read access to openshift-logging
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
  role in, or my ADMIN role (classroom-logging-application-view) is missing: tell me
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
- Classroom only: no security, every trainee can read every index. I delete the indices
  after class (ADMIN clean up at the end)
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
  until I delete it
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
- YAML files are in openshift/ (admin/ holds my setup files), the hand-made span is in payloads/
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
- Already installed (an earlier class setup): then the CSVs are just listed
- No cluster-observability-operator line: do the first ADMIN step of the Logging lab
- Copied CSVs show up in every namespace, so the last command lists all three from one project
</pre>

#### ADMIN - create Tempo
One Tempo for the class: a TempoMonolithic in project tracing-system. All Tempo components in one
pod, traces on a 10Gi disk, and a gateway that checks the OpenShift token of every reader and
writer. The PVC needs a default StorageClass: the first line must print one
```
oc get storageclass | grep '(default)'
cat admin/tempo.yaml
oc apply -f admin/tempo.yaml
oc -n tracing-system wait --for=condition=Ready tempomonolithic/classroom --timeout=600s
oc -n tracing-system get tempomonolithic,pods,pvc
oc -n tracing-system get svc tempo-classroom-gateway
```

Expected output
<pre>
STORAGECLASS (default)   ...
...
namespace/tracing-system created
tempomonolithic.tempo.grafana.com/classroom created
tempomonolithic.tempo.grafana.com/classroom condition met
NAME                                             TEMPO VERSION   READY   AGE
tempomonolithic.tempo.grafana.com/classroom      2.10.x          True    2m

NAME                      READY   STATUS    RESTARTS   AGE
pod/tempo-classroom-0     3/3     Running   0          2m

NAME                                                    STATUS   ...  CAPACITY   STORAGECLASS
persistentvolumeclaim/tempo-storage-tempo-classroom-0   Bound    ...  10Gi       STORAGECLASS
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
  Typical: PVC Pending (no default StorageClass, see the first ADMIN step of the Logging lab)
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
  collector classroom             tracing-system, my class collector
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
- 401: token expired, oc login again and set AUTH again. 403: my ClusterRoleBinding
  classroom-traces-read is missing: tell me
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
  I remove Tempo)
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

