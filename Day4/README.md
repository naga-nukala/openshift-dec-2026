# Day 4

## Lab - Troubleshooting - Project struct in Terminating state
```
oc get namespace jegan -o json | jq '.spec.finalizers = []' | oc replace --raw "/api/v1/namespaces/jegan/finalize" -f -
```

## Lab - Build Triggers
Note
<pre>
ConfigChange 
- The BuildConfig is created
- Editing it later does not start a build
- First build right after oc apply in a new project
- Cause - Build configuration change

ImageChange
- The ImageStreamTag it watches points at a new image digest
- Rebuild when Red Hat ships a patched builder or base image
- Cause - Image change

GitHub webhook
- GitHub POSTs a push event for the branch in spec.source.git.ref
- Build every commit to master
- Cause - GitHub WebHook

Generic webhook
- Anything POSTs to the generic URL, with or without a JSON body
- Jenkins, GitLab CI, Tekton or a cron job asks for a build
- Cause - Generic WebHook
</pre>

```
# Terminal 1
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git && cd spring-ms
git log --oneline -3
FIRST_SHA=$(git rev-parse HEAD)
OLD_SHA=$(git rev-parse HEAD~1)
echo $FIRST_SHA $OLD_SHA

oc delete project jegan
oc new-project jegan

cd ~/openshift-dec-2026
git pull
cd Day4/Build-Triggers-hello-microservice-code/
oc apply -f triggers-imagestreams.yaml
oc get istag openjdk-21:latest
```

Expected output
<pre>
imagestream.image.openshift.io/openjdk-21 created
imagestream.image.openshift.io/hello-microservice created
</pre>

Apply the build config and observe if build starts
```
cd Day4/Build-Triggers-hello-microservice-code/
oc apply -f hello-bc.yaml
oc get builds
oc describe build hello-microservice-1 | grep 'Build trigger cause'
oc logs -f bc/hello-microservice
```

Now change the BuildConfig and check whether a second build starts
```
oc set env bc/hello-microservice MAVEN_ARGS_APPEND="-Dmaven.test.skip=true"
oc get builds
oc get bc hello-microservice -o jsonpath='{.status.lastVersion}{"\n"}'
```
Expected output
<pre>
- Build 1 shows cause Build configuration change , and after oc set env there is still only one build
- Configuration change triggers Build, currently work only when a new BuildConfig is created
- Changing the Git URL, branch or environment of an existing BuildConfig starts nothing
</pre>

Deploy the application so every build is visible
```
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc expose service/hello-microservice --port=8080
oc rollout status deployment/hello-microservice
HOST=$(oc get route hello-microservice -o jsonpath='{.spec.host}')

curl http://$HOST/
```

#### In the Second Terminal
```
HOST=$(oc get route hello-microservice -o jsonpath='{.spec.host}')
while true; do echo "$(date +%T) $(curl -s http://$HOST/) $(oc get deploy hello-microservice
\
-o jsonpath='{..image}' | grep -o 'sha256:.\{12\}')"; sleep 5; done
```

#### In the first terminal
```
oc patch bc/hello-microservice --type=json -p '[
{"op":"add","path":"/spec/triggers/-","value":{"type":"ImageChange","imageChange":
{}}}]'

oc get bc hello-microservice -o jsonpath='{.spec.triggers}' | jq
oc get builds -w
```

#### In the third terminal, simulate a new builder release
```
skopeo list-tags docker://registry.access.redhat.com/ubi9/openjdk-21 | jq -r '.Tags[]' |
grep -E '^1\.[0-9]+$'

oc tag --source=docker registry.access.redhat.com/ubi9/openjdk-21:1.20 openjdk-21:latest

oc get builds -w

# When build 3 starts, see why it started
oc describe build hello-microservice-3 | grep -E 'Build trigger cause|Image ID'
oc get bc hello-microservice -o jsonpath='{.status.imageChangeTriggers}' | jq

# Openshift checks the Red Hat registry every 15 minutes
oc import-image openjdk-21:latest \
--from=registry.access.redhat.com/ubi9/openjdk-21:latest --confirm --scheduled
```

#### Webhook triggers
```
oc create secret generic hello-github-webhook \
--from-literal=WebHookSecretKey=$(openssl rand -hex 20)

oc create secret generic hello-generic-webhook \
--from-literal=WebHookSecretKey=$(openssl rand -hex 20)

oc patch bc/hello-microservice --type=json -p '[
{"op":"add","path":"/spec/triggers/-","value":{"type":"GitHub",
"github":{"secretReference":{"name":"hello-github-webhook"}}}},
{"op":"add","path":"/spec/triggers/-","value":{"type":"Generic",
"generic":{"secretReference":{"name":"hello-generic-webhook"},"allowEnv":true}}}]'

oc describe bc/hello-microservice | grep -A2 Webhook

BASE=https://api.ocp4.palmeto.org:6443/aapis/build.openshift.io/v1/namespaces/jegan/buildcon
figs/hello-microservice/webhooks

GH_SECRET=$(oc get secret hello-github-webhook -o jsonpath='{.data.WebHookSecretKey}' |
base64 -d)

GEN_SECRET=$(oc get secret hello-generic-webhook -o jsonpath='{.data.WebHookSecretKey}' |
base64 -d)

GH_URL=$BASE/$GH_SECRET/github

GEN_URL=$BASE/$GEN_SECRET/generic

echo $GH_URL
```

Allow anonymous web hook calls
```
curl -sk -o /dev/null -w '%{http_code}\n' -X POST \
-H 'X-GitHub-Event: ping' -H 'Content-Type: application/json' -d '{}' $GH_URL

oc apply -f webhook-access.yaml
```
Expected
<pre>
403
rolebinding.rbac.authorization.k8s.io/webhook-access-unauthenticated created
200
</pre>

#### GitHub Webhook - simulate GitHub push event
```
NEW_SHA=$(git ls-remote https://github.com/tektutor/spring-ms.git refs/heads/master | cut -f1)
cat > github-push.json <<EOF
{
"ref": "refs/heads/master",
"head_commit": {
"id": "$NEW_SHA",
"message": "Push event sent with curl",
"author":
{ "name": "jegan", "email": "jegan@example.com" },
"committer": { "name": "jegan", "email": "jegan@example.com" }
}
}
EOF
curl -sk -X POST -H 'X-GitHub-Event: push' -H 'Content-Type: application/json' \
--data-binary @github-push.json $GH_URL | jq -r '.metadata.name'
oc get builds -w

# After build completes
oc describe build hello-microservice-5 | grep -E 'Build trigger cause|Commit|Message'

# Pushes to other branches are ignored
sed 's#refs/heads/master#refs/heads/feature#' github-push.json > github-feature.json
curl -sk -X POST -H 'X-GitHub-Event: push' -H 'Content-Type: application/json' \
--data-binary @github-feature.json $GH_URL
oc get builds | tail -1

# Generic webhook
curl -sk -X POST $GEN_URL | jq -r '.metadata.name'
oc describe build hello-microservice-6 | grep 'Build trigger cause'

cat > generic-rollback.json <<EOF
{
"git": {
"uri": "https://github.com/tektutor/spring-ms.git",
"ref": "master",
"commit": "$OLD_SHA",
"author":
{ "name": "CI Bot", "email": "ci@example.com" },
"committer": { "name": "CI Bot", "email": "ci@example.com" },
"message": "Roll back to the previous commit"
},
"env": [
{ "name": "BUILD_REASON", "value": "rollback" }
]
}
EOF
curl -sk -X POST -H 'Content-Type: application/json' \
--data-binary @generic-rollback.json $GEN_URL | jq -r '.metadata.name'

oc describe build hello-microservice-7 | grep -E 'Build trigger cause|Commit'
oc get build hello-microservice-7 -o jsonpath='{.spec.strategy.sourceStrategy.env}' | jq
```
Expected output
<pre>
hello-microservice-6
Build trigger cause:Generic WebHook
hello-microservice-7
Build trigger cause:
Commit:Generic WebHook
8c7e7aa (Roll back to the previous commit)
[
{ "name": "MAVEN_ARGS_APPEND", "value": "-Dmaven.test.skip=true" },
{ "name": "BUILD_REASON", "value": "rollback" }
]
</pre>


#### Compare all build causes
```
COLS='NAME:.metadata.name,CAUSE:.spec.triggeredBy[0].message'
COLS="$COLS,COMMIT:.spec.revision.git.commit,STATUS:.status.phase"
oc get builds -l buildconfig=hello-microservice -o custom-columns="$COLS"
```

#### Turn off Triggers
```
oc set triggers bc/hello-microservice
oc patch bc/hello-microservice --type=json -p
'[{"op":"add","path":"/spec/triggers/1/imageChange/paused","value":true}]'

oc set triggers bc/hello-microservice --from-image=openjdk-21:latest --remove
oc set triggers bc/hello-microservice --remove-all
oc delete project jegan
rm -f triggers-imagestreams.yaml hello-bc.yaml webhook-access.yaml \
github-*.json generic-rollback.json
```

## Lab - ConfigMaps

```
cd ~
git clone https://github.com/tektutor/spring-ms.git && cd spring-ms
```

Replace the pom.xml with the one in solution folder
```
cd ~/openshift-dec-2026
git pull
cd Day4/ConfigMaps-hello-microservice-code/solution

# Replace pom.xml
cp pom.xml ~/spring-ms

# Replace Application.java
cp src/main/java/com/example/springboot/Application.java src/main/java/com/example/springboot/Application.java

# Replace HelloController.java
cp src/main/java/com/example/springboot/HelloController.java src/main/java/com/example/springboot/HelloController.java

# Copy
cp src/main/resources/application.yaml src/main/resources/application.yaml


# Point the Dockerfile at Java 21
cd ~/spring-ms
mvn -q package -DskipTests
java -jar target/spring-hello-1.0.jar &
curl -s localhost:8080/config; echo
HELLO_MESSAGE="Hi from my shell" java -jar target/spring-hello-1.0.jar
# Ctrl+C after it
```

Expected output
<pre>
{"message":"Hello Microservice 1.0 !","environment":"local","activeProfiles":
[],"messageSource":"default in HelloProperties.java"}
</pre>

#### Build and deploy with S2I
```
oc login -u jegan https://api.ocp4.palmeto.org:6443
oc new-project jegan
oc new-build --name=hello-microservice --binary=true \
registry.access.redhat.com/ubi9/openjdk-21:latest
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
```

Expose the app and add a readiness probe on the Actuator port. The probe makes every rollout in this lab
wait until the new pod is ready, so the Route never sends traffic to a starting pod
```
oc expose service/hello-microservice --port=8080
oc set probe deploy/hello-microservice --readiness \
--get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc rollout status deploy/hello-microservice
HOST=$(oc get route hello-microservice -o jsonpath='{.spec.host}')
curl -s http://$HOST/; echo
curl -s http://$HOST/config | jq
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://$HOST/actuator/refresh
```

Expected output
<pre>
Uploading directory "." as binary input for the build ...
...
[INFO] BUILD SUCCESS
INFO Copying deployments from target to /deployments...
'/tmp/src/target/spring-hello-1.0.jar' -> '/deployments/spring-hello-1.0.jar'
...
Push successful
route.route.openshift.io/hello-microservice exposed
deployment.apps/hello-microservice probes updated
deployment "hello-microservice" successfully rolled out
Hello Microservice 1.0 !
{
"message": "Hello Microservice 1.0 !",
"environment": "local",
"activeProfiles": [],
"messageSource": "default in HelloProperties.java"
}
404
</pre>

Creating ConfigMaps from literal
```
oc create configmap hello-env \
--from-literal=HELLO_MESSAGE="Hello from a ConfigMap env var" \
--from-literal=HELLO_ENVIRONMENT=training
```

From an environment variable
```
cat > team.env <<'EOF'
NAME=payments
SUPPORT_EMAIL=payments-team@example.com
EOF
oc create configmap hello-team --from-env-file=team.env
```

From files
```
echo "Welcome to hello-microservice, version 1" > welcome.txt
printf 'feature.new-checkout=false\nfeature.dark-mode=true\n' > flags.properties
oc create configmap hello-files --from-file=welcome.txt --from-file=flags.properties
```

From Day4/ConfigMaps-hello-microservice-code/openshift
```
oc apply -f hello-limits.yaml

#Inspect
oc get configmaps
oc get configmap hello-env -o yaml | grep -A3 '^data'
oc extract configmap/hello-files --to=-

# Try to change immutable
oc patch configmap hello-limits --type=merge -p '{"data":{"MAX_ITEMS":"100"}}'
```

Expected output
<pre>
NAME
hello-envDATA
2AGE
48s
hello-files
hello-limits
hello-team
kube-root-ca.crt
openshift-service-ca.crt2
2
2
1
121s
6s
35s
9m
9m
data:
HELLO_ENVIRONMENT: training
HELLO_MESSAGE: Hello from a ConfigMap env var
# flags.properties
feature.new-checkout=false
feature.dark-mode=true
# welcome.txt
Welcome to hello-microservice, version 1
The ConfigMap "hello-limits" is invalid: data: Forbidden: field is immutable when `immutable` is set
</pre>

Note
<pre>
- Two ConfigMaps you did not create
- OpenShift puts kube-root-ca.crt and openshift-service-ca.crt in every project
- Pods use them to trust the API server and the service CA, so leave them alone
</pre>

#### ConfigMaps as environment variables
```
oc set env deploy/hello-microservice --from=configmap/hello-env
oc set env deploy/hello-microservice --list
oc rollout status deploy/hello-microservice
curl -s http://$HOST/config | jq
```

Add hello-team with a prefix, so its generic key NAME cannot clash with anything else
```
oc set env deploy/hello-microservice --from=configmap/hello-team --prefix=TEAM_
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- env | grep -E '^(HELLO|TEAM)_'
```

Change the configmap and look at the app
```
oc patch configmap hello-env --type=merge \
-p '{"data":{"HELLO_MESSAGE":"Changed in the ConfigMap"}}'
sleep 90; curl -s http://$HOST/; echo
oc exec deploy/hello-microservice -- printenv HELLO_MESSAGE
```

Restart the pods so they read the variables again
```
oc rollout restart deploy/hello-microservice
oc rollout status deploy/hello-microservice
curl -s http://$HOST/; echo
```

Remove all four variables
```
oc set env deploy/hello-microservice \
HELLO_MESSAGE- HELLO_ENVIRONMENT- TEAM_NAME- TEAM_SUPPORT_EMAIL-
```

Expected output
<pre>
deployment.apps/hello-microservice updated
# deployments/hello-microservice, container hello-microservice
# HELLO_ENVIRONMENT from configmap hello-env, key HELLO_ENVIRONMENT
# HELLO_MESSAGE from configmap hello-env, key HELLO_MESSAGE
{
"message": "Hello from a ConfigMap env var",
"environment": "training",
"activeProfiles": [],
"messageSource": "systemEnvironment"
}
HELLO_ENVIRONMENT=training
HELLO_MESSAGE=Hello from a ConfigMap env var
TEAM_NAME=payments
TEAM_SUPPORT_EMAIL=payments-team@example.com
configmap/hello-env patched
Hello from a ConfigMap env var
Hello from a ConfigMap env var
deployment.apps/hello-microservice restarted
Changed in the ConfigMap
</pre>

#### ConfigMaps as mounted files
```
oc rollout pause deploy/hello-microservice
oc set volume deploy/hello-microservice --add --name=hello-files \
--type=configmap --configmap-name=hello-files --mount-path=/etc/hello
oc set volume deploy/hello-microservice --add --name=welcome-subpath \
--type=configmap --configmap-name=hello-files \
--sub-path=welcome.txt --mount-path=/opt/app-welcome.txt
oc rollout resume deploy/hello-microservice
oc rollout status deploy/hello-microservice
```
