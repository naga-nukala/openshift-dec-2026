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
  and add the alertmanager block of admin/user-workload-monitoring-config.yaml under config.yaml: |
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
- The documented way binds the role per project, once the project exists. Use it for long-lived
  projects such as jegan-booknook-dev:
  oc adm policy add-role-to-user alert-routing-edit jegan -n jegan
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
