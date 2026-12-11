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
