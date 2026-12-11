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
