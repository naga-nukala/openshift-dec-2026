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
oc -n openshift-user-workload-monitoring get configmap user-workload-monitoring-config -o yaml
oc create -f admin/user-workload-monitoring-config.yaml
UWM=openshift-user-workload-monitoring
until oc -n $UWM get pod alertmanager-user-workload-0 >/dev/null 2>&1; do sleep 10; done
oc -n $UWM wait --for=condition=Ready pod --all --timeout=300s
oc -n $UWM get pods -l app.kubernetes.io/name=alertmanager
```

Expected output
<pre>
Error from server (NotFound): configmaps "user-workload-monitoring-config" not found
configmap/user-workload-monitoring-config created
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
- The first command shows whether the ConfigMap already exists. If it does (it holds other
  settings such as retention), oc create answers AlreadyExists. Then do not replace it: run
  oc -n openshift-user-workload-monitoring edit configmap user-workload-monitoring-config
  and add under config.yaml: |
    alertmanager:
      enabled: true
      enableAlertmanagerConfig: true
- enabled: true starts alertmanager-user-workload. enableAlertmanagerConfig: true makes it read
  the AlertmanagerConfig objects of user projects
- Silences live in this Alertmanager. Without a persistent volume they are lost when its pods
  restart. Fine for class
</pre>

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
- Version 5.26.0 is the newest in the catalog as of December 2026. Yours may be newer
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
until [ "$(oc get grafana hello-grafana -o jsonpath="$S")" = complete/success ]; do
    sleep 5; done
oc rollout status deploy/hello-grafana-deployment
oc get grafana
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
oc get grafanadatasource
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
oc get grafanadashboard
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
oc get grafanadashboard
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
- 3a needs internet from the operator pod. If it fails, oc describe grafanadashboard
  jvm-micrometer shows the download error. 3b is the offline way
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
oc get grafanafolder,grafanadashboard
oc get grafanadashboard hello-microservice -o jsonpath='{.spec.json}' \
    | jq -r '.templating.list[].name, (.panels[] | "\(.type)\t\(.title)")'
```

Expected output
<pre>
grafanafolder.grafana.integreatly.org/hello-folder created
grafanadashboard.grafana.integreatly.org/hello-microservice created
NAME                                                 NO MATCHING INSTANCES   LAST RESYNC   AGE
grafanafolder.grafana.integreatly.org/hello-folder                           19s           20s
NAME                                                       NO MATCHING INSTANCES   LAST RESYNC ...
grafanadashboard.grafana.integreatly.org/hello-microservice                         18s         ...
grafanadashboard.grafana.integreatly.org/jvm-micrometer                             2m          ...
grafanadashboard.grafana.integreatly.org/spring-boot-http                           1m          ...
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
