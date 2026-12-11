## Lab - Deployment Strategies

Note
<pre>
- Replace jegan with your Linux user everywhere, including the Route hosts hello-jegan... and
  hello-beta-jegan...
- Lab files: ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class.
  Trainees skip them. Only Step 8 (Argo Rollouts) needs them
- The app is the one from the Sidecar Containers lab plus one endpoint: /version prints the
  version and the pod that answered, for example "v1 hello-6c9b7d8f5-p4x2n"
- Step 0 builds it twice: image stream tags hello-microservice:v1 and hello-microservice:v2
- YAML files are in openshift/
</pre>

Topics
<pre>
1. Rolling Update              -> hello (4 pods), v1 to v2 with no failed request
2. Recreate                    -> hello, v2 to v1 with a short outage
3. Rollout History             -> hello, a bad release v3 and the revision list
4. Rollback                    -> hello, oc rollout undo
5. Blue-Green Deployment       -> hello-blue (v1), hello-green (v2), Route hello
6. Canary Deployment           -> Route hello, 90/10, 50/50, 0/100
7. A/B Deployment              -> Route hello, 50/50 with a sticky cookie
8. Argo Rollouts Overview      -> hello-rollout, canary steps with a pause
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - install Red Hat OpenShift GitOps and Argo Rollouts
The operator runs one Argo Rollouts controller in namespace argo-rollouts. It watches every project
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code/openshift
oc apply -f admin/openshift-gitops-operator.yaml
until oc -n openshift-gitops-operator get csv 2>/dev/null | grep -q Succeeded; do sleep 10; done
until oc get crd rolloutmanagers.argoproj.io >/dev/null 2>&1; do sleep 5; done
oc apply -f admin/rollout-manager.yaml
until oc -n argo-rollouts get deploy argo-rollouts >/dev/null 2>&1; do sleep 5; done
oc -n argo-rollouts rollout status deploy/argo-rollouts
oc apply -f admin/argo-rollouts-for-users.yaml
oc get crd rollouts.argoproj.io
```

Expected output
<pre>
namespace/openshift-gitops-operator created
operatorgroup.operators.coreos.com/openshift-gitops-operator created
subscription.operators.coreos.com/openshift-gitops-operator created
namespace/argo-rollouts created
rolloutmanager.argoproj.io/argo-rollouts created
deployment "argo-rollouts" successfully rolled out
clusterrole.rbac.authorization.k8s.io/classroom-argo-rollouts-edit created
NAME                   CREATED AT
rollouts.argoproj.io   2026-12-10T09:12:44Z
</pre>

Note
<pre>
- GitOps already installed? Add the CLUSTER_SCOPED_ARGO_ROLLOUTS_NAMESPACES env entry to its
  Subscription instead (oc apply replaces the whole env list)
- The operator also creates the default Argo CD in openshift-gitops. This lab does not use it
- argo-rollouts-for-users.yaml adds Rollout rights to the admin and edit roles, so each trainee
  can create Rollouts in their own project
</pre>

#### ADMIN - install the Argo Rollouts kubectl plugin on the lab machine
oc finds the plugin by its file name, so it runs as "oc argo rollouts"
```
cd /tmp
curl -sLO https://github.com/argoproj/argo-rollouts/releases/latest/download/\
kubectl-argo-rollouts-linux-amd64
sudo install -m 0755 kubectl-argo-rollouts-linux-amd64 /usr/local/bin/kubectl-argo-rollouts
rm kubectl-argo-rollouts-linux-amd64
oc argo rollouts version
```

Expected output
<pre>
kubectl-argo-rollouts: v1.8.x+...
  BuildDate: ...
</pre>

## Lab steps

#### Prepare - build v1 and v2 of the app
Fresh clone, then copy in the solution (the Sidecar Containers app plus VersionController.java)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

Build v1 and tag it
```
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc tag hello-microservice:latest hello-microservice:v1
```

Change one line, build v2 and tag it
```
sed -i 's/"v1"/"v2"/' src/main/java/com/example/springboot/VersionController.java
grep 'VERSION =' src/main/java/com/example/springboot/VersionController.java
oc start-build hello-microservice --from-dir=. --follow
oc tag hello-microservice:latest hello-microservice:v2
oc set image-lookup hello-microservice
oc get istag
```

Expected output
<pre>
...
Push successful
Tag hello-microservice:v1 set to hello-microservice@sha256:3f1a...
    private static final String VERSION = "v2";
...
Push successful
Tag hello-microservice:v2 set to hello-microservice@sha256:9c07...
imagestream.image.openshift.io/hello-microservice image lookup updated
NAME                        IMAGE REFERENCE                                          ...
hello-microservice:latest   image-registry.openshift-image-registry.svc:5000/jegan/...
hello-microservice:v1       image-registry.openshift-image-registry.svc:5000/jegan/...
hello-microservice:v2       image-registry.openshift-image-registry.svc:5000/jegan/...
openjdk-21:latest           registry.access.redhat.com/ubi9/openjdk-21@sha256:...
</pre>

Note
<pre>
- v1 and v2 are two different images. A later build changes latest, never v1 or v2
- oc set image-lookup lets a Deployment use the short name hello-microservice:v1
</pre>

#### 1. Rolling Update
The default strategy. New pods start one by one, old pods stop once the new ones are Ready.
Deploy v1 with 4 pods, a readiness probe, maxSurge 1 and maxUnavailable 0, and expose it
```
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code
oc apply -f openshift/hello-deployment.yaml
oc rollout status deploy/hello
oc expose deploy/hello --port=8080
oc expose svc/hello
oc get route hello
oc get deploy hello -o jsonpath='{.spec.strategy}{"\n"}'
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version
```

Expected output
<pre>
deployment.apps/hello created
deployment "hello" successfully rolled out
service/hello exposed
route.route.openshift.io/hello exposed
NAME    HOST/PORT                            PATH   SERVICES   PORT   TERMINATION   WILDCARD
hello   hello-jegan.apps.ocp4.palmeto.org           hello      8080                 None
{"rollingUpdate":{"maxSurge":1,"maxUnavailable":0},"type":"RollingUpdate"}
v1 hello-6c9b7d8f5-p4x2n
</pre>

Start a loop in the background: 150 requests, one every half second, saved to rolling.log.
Then roll out v2 while it runs
```
for i in $(seq 150); do curl -sf -m 2 http://hello-jegan.apps.ocp4.palmeto.org/version \
    || echo failed; sleep 0.5; done > rolling.log &
oc set image deploy/hello hello-microservice=hello-microservice:v2
oc annotate deploy/hello kubernetes.io/change-cause="v2 rolling update"
oc rollout status deploy/hello
wait
cut -d' ' -f1 rolling.log | uniq -c
grep -c failed rolling.log
```

Expected output
<pre>
[1] 48210
deployment.apps/hello image updated
deployment.apps/hello annotated
Waiting for deployment "hello" rollout to finish: 1 out of 4 new replicas have been updated...
Waiting for deployment "hello" rollout to finish: 2 out of 4 new replicas have been updated...
Waiting for deployment "hello" rollout to finish: 3 out of 4 new replicas have been updated...
Waiting for deployment "hello" rollout to finish: 1 old replicas are pending termination...
deployment "hello" successfully rolled out
[1]+  Done    for i in $(seq 150); do ...
     22 v1
      3 v2
      4 v1
      2 v2
      5 v1
    114 v2
0
</pre>

Note
<pre>
- For a few seconds v1 and v2 answer side by side. That is normal for a rolling update
- 0 failed requests: the readiness probe keeps traffic away from a pod that is still starting,
  and maxUnavailable 0 keeps 4 Ready pods at all times
- The app must cope with two versions live at once (API, database schema)
</pre>

#### 2. Recreate
Recreate stops all old pods first, then starts the new ones. Switch to Recreate and go back to v1
```
oc patch deploy/hello --type=merge \
    -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
for i in $(seq 100); do curl -sf -m 2 http://hello-jegan.apps.ocp4.palmeto.org/version \
    || echo failed; sleep 0.5; done > recreate.log &
oc set image deploy/hello hello-microservice=hello-microservice:v1
oc annotate deploy/hello kubernetes.io/change-cause="v1 again with Recreate"
oc rollout status deploy/hello
wait
cut -d' ' -f1 recreate.log | uniq -c
```

Expected output
<pre>
deployment.apps/hello patched
[1] 48377
deployment.apps/hello image updated
deployment.apps/hello annotated
Waiting for deployment "hello" rollout to finish: 0 out of 4 new replicas have been updated...
Waiting for deployment "hello" rollout to finish: 0 of 4 updated replicas are available...
deployment "hello" successfully rolled out
[1]+  Done    for i in $(seq 100); do ...
      6 v2
     27 failed
     67 v1
</pre>

Go back to the rolling strategy for the next steps
```
oc patch deploy/hello --type=merge -p '{"spec":{"strategy":{"type":"RollingUpdate",
    "rollingUpdate":{"maxSurge":1,"maxUnavailable":0}}}}'
```

Note
<pre>
- No mixed versions, but every request fails until a new pod is Ready
- Use Recreate when two versions must never run together: a schema change the old code
  cannot read, or a ReadWriteOnce volume that only one pod can mount (Volumes lab)
- Changing the strategy alone starts no rollout: it is not part of the pod template
</pre>

#### 3. Rollout History
Every change to the pod template makes a new ReplicaSet and a new revision.
Ship a bad release: tag v3 does not exist
```
oc set image deploy/hello hello-microservice=hello-microservice:v3
oc annotate deploy/hello kubernetes.io/change-cause="v3 bad release"
oc rollout status deploy/hello --timeout=60s
oc get pods -l app=hello
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version
```

Expected output
<pre>
deployment.apps/hello image updated
deployment.apps/hello annotated
Waiting for deployment "hello" rollout to finish: 1 out of 4 new replicas have been updated...
error: timed out waiting for the condition
NAME                     READY   STATUS             RESTARTS   AGE
hello-5d8c7b9f6-7xk2p    0/1     ImagePullBackOff   0          62s
hello-6c9b7d8f5-b8n4r    1/1     Running            0          4m
hello-6c9b7d8f5-k2w9d    1/1     Running            0          4m
hello-6c9b7d8f5-p4x2n    1/1     Running            0          4m
hello-6c9b7d8f5-z7q5m    1/1     Running            0          4m
v1 hello-6c9b7d8f5-k2w9d
</pre>

Read the history and one revision
```
oc rollout history deploy/hello
oc rollout history deploy/hello --revision=2 | grep Image
oc get rs -l app=hello
```

Expected output
<pre>
deployment.apps/hello
REVISION  CHANGE-CAUSE
2         v2 rolling update
3         v1 again with Recreate
4         v3 bad release

    Image:	hello-microservice:v2
NAME               DESIRED   CURRENT   READY   AGE
hello-5d8c7b9f6    1         1         0       90s
hello-6c9b7d8f5    4         4         4       9m
hello-7f4d6b8c5    0         0         0       6m
</pre>

Note
<pre>
- Revision 1 is gone: v1 again reused its ReplicaSet, which became revision 3
- Each revision is a ReplicaSet scaled to 0. revisionHistoryLimit (default 10) keeps the last 10
- CHANGE-CAUSE is the kubernetes.io/change-cause annotation. Without it the column says none
- The bad pod never got traffic and no good pod was removed (maxUnavailable 0)
</pre>

#### 4. Rollback
Undo goes back to the previous revision. --to-revision picks any revision from the history
```
oc rollout undo deploy/hello
oc rollout status deploy/hello
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version
oc rollout undo deploy/hello --to-revision=2
oc rollout status deploy/hello
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version
oc rollout history deploy/hello
```

Expected output
<pre>
deployment.apps/hello rolled back
deployment "hello" successfully rolled out
v1 hello-6c9b7d8f5-p4x2n
deployment.apps/hello rolled back
Waiting for deployment "hello" rollout to finish: 1 out of 4 new replicas have been updated...
...
deployment "hello" successfully rolled out
v2 hello-7f4d6b8c5-m9t2x
deployment.apps/hello
REVISION  CHANGE-CAUSE
4         v3 bad release
5         v1 again with Recreate
6         v2 rolling update
</pre>

Remove hello before the next step
```
oc delete deployment/hello service/hello route/hello
```

Note
<pre>
- A rollback is a normal rolling update to an old pod template. It also gets a new revision number
- The first undo was instant: the v1 pods were still running, only the bad pod was removed
- A rollback restores the pod template only. Not ConfigMaps, Secrets or the database
</pre>

#### 5. Blue-Green Deployment
Run both versions at full size, each with its own Service. The Route sends all traffic to one of them.
Blue = v1, green = v2
```
oc create deployment hello-blue --image=hello-microservice:v1 --replicas=2 --port=8080
oc create deployment hello-green --image=hello-microservice:v2 --replicas=2 --port=8080
oc set probe deploy/hello-blue deploy/hello-green --readiness --get-url=http://:8080/readyz
oc expose deploy/hello-blue --port=8080
oc expose deploy/hello-green --port=8080
oc rollout status deploy/hello-blue
oc rollout status deploy/hello-green
oc expose svc/hello-blue --name=hello
oc get route hello
for i in $(seq 10); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
```

Expected output
<pre>
deployment.apps/hello-blue created
deployment.apps/hello-green created
deployment.apps/hello-blue probes updated
deployment.apps/hello-green probes updated
service/hello-blue exposed
service/hello-green exposed
deployment "hello-blue" successfully rolled out
deployment "hello-green" successfully rolled out
route.route.openshift.io/hello exposed
NAME    HOST/PORT                            PATH   SERVICES     PORT   TERMINATION   WILDCARD
hello   hello-jegan.apps.ocp4.palmeto.org           hello-blue   8080                 None
     10 v1
</pre>

Test green inside the cluster before any user sees it. Then switch the Route to green, and back
```
oc exec deploy/hello-blue -- curl -s hello-green:8080/version
oc patch route hello --type=merge -p '{"spec":{"to":{"name":"hello-green"}}}'
sleep 5
for i in $(seq 10); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
oc patch route hello --type=merge -p '{"spec":{"to":{"name":"hello-blue"}}}'
sleep 5
for i in $(seq 10); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
```

Expected output
<pre>
v2 hello-green-7b9c6d5f4-q8w2e
route.route.openshift.io/hello patched
     10 v2
route.route.openshift.io/hello patched
     10 v1
</pre>

Note
<pre>
- The switch is one change to the Route: every user moves at once, no mixed versions
- Rollback is the same command back to blue, in seconds, because blue still runs
- Cost: both versions run at full size during the release
- Once green is good, scale blue to 0 or make it the next release's green
</pre>

#### 6. Canary Deployment
Send a small share of users to the new version, watch it, then raise the share.
A Route can split traffic by weight across up to 4 Services
```
oc set route-backends hello hello-blue=90 hello-green=10
oc set route-backends hello
sleep 5
for i in $(seq 100); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
oc set route-backends hello hello-blue=50 hello-green=50
sleep 5
for i in $(seq 100); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
oc set route-backends hello hello-blue=0 hello-green=100
sleep 5
for i in $(seq 100); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
```

Expected output
<pre>
route.route.openshift.io/hello backends updated
NAME          KIND     TO           WEIGHT
routes/hello  Service  hello-blue   90 (90%)
routes/hello  Service  hello-green  10 (10%)
     91 v1
      9 v2
route.route.openshift.io/hello backends updated
     52 v1
     48 v2
route.route.openshift.io/hello backends updated
    100 v2
</pre>

See the weights in the Route itself
```
oc get route hello -o jsonpath='{.spec.to}{"\n"}{.spec.alternateBackends}{"\n"}'
```

Expected output
<pre>
{"kind":"Service","name":"hello-blue","weight":0}
[{"kind":"Service","name":"hello-green","weight":100}]
</pre>

Note
<pre>
- oc set route-backends writes spec.to and spec.alternateBackends with a weight each
- Counts land near the weights, not exactly on them. Use 100 or more requests to see the split
- Rollback at any point: oc set route-backends hello hello-blue=100 hello-green=0
- A canary needs a signal: error rate, latency or logs of the green pods before each raise
</pre>

#### 7. A/B Deployment
Two versions live at the same time, and each user stays on one of them, so you can compare
how the groups behave. The router sets a cookie that pins a user to the pod that served them.
Name the cookie ab_group and split 50/50
```
oc set route-backends hello hello-blue=50 hello-green=50
oc annotate route hello router.openshift.io/cookie_name=ab_group
sleep 5
for user in alice bob carol dave; do
    for i in 1 2 3; do
        echo -n "$user "
        curl -s -b $user.txt -c $user.txt http://hello-jegan.apps.ocp4.palmeto.org/version
    done
done
grep -o 'ab_group.*' alice.txt
```

Expected output
<pre>
route.route.openshift.io/hello backends updated
route.route.openshift.io/hello annotated
alice v2 hello-green-7b9c6d5f4-q8w2e
alice v2 hello-green-7b9c6d5f4-q8w2e
alice v2 hello-green-7b9c6d5f4-q8w2e
bob v1 hello-blue-5f7d8c9b6-h4j8k
bob v1 hello-blue-5f7d8c9b6-h4j8k
bob v1 hello-blue-5f7d8c9b6-h4j8k
carol v1 hello-blue-5f7d8c9b6-x2m7p
carol v1 hello-blue-5f7d8c9b6-x2m7p
carol v1 hello-blue-5f7d8c9b6-x2m7p
dave v2 hello-green-7b9c6d5f4-r5t9n
dave v2 hello-green-7b9c6d5f4-r5t9n
dave v2 hello-green-7b9c6d5f4-r5t9n
ab_group	8a1f3c9e0b7d42e5a6c1f08d93b2e7a4
</pre>

Give testers their own URL straight to version B
```
oc expose svc/hello-green --name=hello-beta
curl -s http://hello-beta-jegan.apps.ocp4.palmeto.org/version
```

Expected output
<pre>
route.route.openshift.io/hello-beta exposed
v2 hello-green-7b9c6d5f4-q8w2e
</pre>

Note
<pre>
- Canary asks "is the new version safe?"; A/B asks "which version works better?"
- Each user keeps the same version while the cookie lives. Without a cookie (no -b) every
  request is a new pick
- A browser keeps the cookie the same way: open the URL in two private windows to see A and B
- Routes split by weight and cookie only. To split by a header or a user group (for example
  x-group: beta), use Gateway API HTTPRoute matches or OpenShift Service Mesh
</pre>

#### 8. Argo Rollouts Overview
Argo Rollouts replaces a Deployment with a Rollout that runs the canary steps for you:
set a weight, pause, check, go on. It needs the ADMIN setup. Check that you can use it
```
oc api-resources --api-group=argoproj.io | grep -w Rollout
oc auth can-i create rollouts.argoproj.io
oc argo rollouts version
```

Expected output
<pre>
rollouts     ro     argoproj.io/v1alpha1     true     Rollout
yes
kubectl-argo-rollouts: v1.8.x+...
</pre>

Create the Rollout with v1 (steps: 25%, pause until promoted, 50%, pause 30s, 100%),
a Service and a Route for it
```
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code
oc apply -f openshift/hello-rollout.yaml
oc create service clusterip hello-rollout --tcp=8080:8080
oc expose svc/hello-rollout
oc argo rollouts status hello-rollout --timeout=3m
```

Expected output
<pre>
rollout.argoproj.io/hello-rollout created
service/hello-rollout created
route.route.openshift.io/hello-rollout exposed
Progressing - more replicas need to be updated
...
Healthy
</pre>

Release v2. The Rollout stops at step 1 (25%) and waits
```
oc argo rollouts set image hello-rollout hello-microservice=hello-microservice:v2
sleep 40
oc argo rollouts get rollout hello-rollout
for i in $(seq 40); do curl -s http://hello-rollout-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
```

Expected output
<pre>
rollout "hello-rollout" image updated
Name:            hello-rollout
Namespace:       jegan
Status:          Paused
Message:         CanaryPauseStep
Strategy:        Canary
  Step:          1/5
  SetWeight:     25
  ActualWeight:  25
Images:          hello-microservice:v1 (stable)
                 hello-microservice:v2 (canary)
Replicas:
  Desired:       4
  Current:       4
  Updated:       1
  Ready:         4
  Available:     4
...
     31 v1
      9 v2
</pre>

Promote: the Rollout goes on to 50%, waits 30 seconds by itself, then 100%
```
oc argo rollouts promote hello-rollout
oc argo rollouts status hello-rollout --timeout=3m
oc argo rollouts get rollout hello-rollout | head -12
```

Expected output
<pre>
rollout 'hello-rollout' promoted
Progressing - more replicas need to be updated
...
Healthy
Name:            hello-rollout
Namespace:       jegan
Status:          Healthy
Strategy:        Canary
  Step:          5/5
  SetWeight:     100
  ActualWeight:  100
Images:          hello-microservice:v2 (stable)
Replicas:
  Desired:       4
  Current:       4
</pre>

Note
<pre>
- Without a traffic router the weight is the share of pods: 1 of 4 pods = 25%
- oc argo rollouts abort hello-rollout sends all pods back to the stable version
- Argo Rollouts can also set OpenShift Route weights (the OpenShift route traffic plugin)
  and check Prometheus metrics with an AnalysisTemplate, so the promote happens without you
- The plugin also prints the ReplicaSets and pods as a tree; head -12 cuts that part
- In a terminal the Status line also shows an icon
</pre>

#### Clean up
```
rm -f rolling.log recreate.log alice.txt bob.txt carol.txt dave.txt
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```
