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
cd Day4/Build-Triggers-hello-microservice-code/openshift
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
cd Day4/Build-Triggers-hello-microservice-code/openshift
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

BASE=https://api.ocp4.palmeto.org:6443/apis/build.openshift.io/v1/namespaces/jegan/buildconfigs/hello-microservice/webhooks

GH_SECRET=$(oc get secret hello-github-webhook -o jsonpath='{.data.WebHookSecretKey}' | base64 -d)

GEN_SECRET=$(oc get secret hello-generic-webhook -o jsonpath='{.data.WebHookSecretKey}' | base64 -d)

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
cd payloads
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
oc describe build hello-microservice-4 | grep -E 'Build trigger cause|Commit|Message'

# Pushes to other branches are ignored
sed 's#refs/heads/master#refs/heads/feature#' github-push.json > github-feature.json
curl -sk -X POST -H 'X-GitHub-Event: push' -H 'Content-Type: application/json' \
--data-binary @github-feature.json $GH_URL
oc get builds | tail -1

# Generic webhook
curl -sk -X POST $GEN_URL | jq -r '.metadata.name'
oc describe build hello-microservice-5 | grep 'Build trigger cause'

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

oc describe build hello-microservice-6 | grep -E 'Build trigger cause|Commit'
oc get build hello-microservice-6 -o jsonpath='{.spec.strategy.sourceStrategy.env}' | jq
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

Note
<pre>
- Trainer project is jegan. Replace jegan with your Linux user everywhere
- App code: ~/spring-ms (clone of https://github.com/tektutor/spring-ms.git)
- Lab files: ~/openshift-dec-2026/Day4/ConfigMaps-hello-microservice-code (solution/ and openshift/)
- Files you create during the lab go in ~/configmaps-lab, so the training repo stays clean for git pull
- Keep ~/spring-ms at the end. The Secrets and Vault lab starts from it
</pre>

#### Clone spring-ms and get the lab files
```
cd ~
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git && cd spring-ms

cd ~/openshift-dec-2026
git pull
```

#### Upgrade the clone to Spring Boot 4 with the solution files
pom.xml moves to Spring Boot 4.0.10, Java 21 and Spring Cloud 2025.1.5, and adds Actuator and spring-cloud-starter.
The Dockerfile now points at Java 21, so it keeps working for the Buildah lab. This lab builds with S2I and does not use it.
```
cd ~/openshift-dec-2026/Day4/ConfigMaps-hello-microservice-code/solution

# pom.xml and Dockerfile
cp pom.xml Dockerfile ~/spring-ms/

# Application.java, HelloController.java and the new HelloProperties.java
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/

# application.yaml (Actuator on port 8081)
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/application.yaml ~/spring-ms/src/main/resources/

cd ~/spring-ms
git status --short
```

Expected output
<pre>
 M Dockerfile
 M pom.xml
 M src/main/java/com/example/springboot/Application.java
 M src/main/java/com/example/springboot/HelloController.java
?? src/main/java/com/example/springboot/HelloProperties.java
?? src/main/resources/
</pre>

Optional, if you have Java 21 and Maven: build and run locally
```
cd ~/spring-ms
mvn -q package -DskipTests

java -jar target/spring-hello-1.0.jar &
sleep 15; curl -s localhost:8080/config; echo
kill %1

HELLO_MESSAGE="Hi from my shell" java -jar target/spring-hello-1.0.jar &
sleep 15; curl -s localhost:8080/config; echo
kill %1
```

Expected output
<pre>
{"message":"Hello Microservice 1.0 !","environment":"local","activeProfiles":[],"messageSource":"default in HelloProperties.java"}
{"message":"Hi from my shell","environment":"local","activeProfiles":[],"messageSource":"systemEnvironment"}
</pre>

#### Build and deploy with S2I
The build uploads your ~/spring-ms folder. It takes 2 to 4 minutes, mostly Maven downloads.
```
oc login -u kubeadmin -p 'sv3Je-M2IaS-qLuXw-gIuPU' --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc delete project jegan --ignore-not-found
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
oc new-project jegan

cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
```

Expose the app and add a readiness probe on the Actuator port. The probe makes every rollout in this lab wait until the new pod is ready, so the Route never sends traffic to a starting pod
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

Note
<pre>
- 404 is correct: /actuator/refresh listens on 8081, which the Service and Route never expose
</pre>

#### In the second terminal, keep this loop running for the rest of the lab
```
HOST=$(oc get route hello-microservice -o jsonpath='{.spec.host}')
while true; do echo "$(date +%T) $(curl -s http://$HOST/)"; sleep 5; done
```

#### Creating ConfigMaps
Back in the first terminal. Work in a scratch folder
```
mkdir -p ~/configmaps-lab && cd ~/configmaps-lab
```

From literals
```
oc create configmap hello-env \
    --from-literal=HELLO_MESSAGE="Hello from a ConfigMap env var" \
    --from-literal=HELLO_ENVIRONMENT=training
```

From an env file. Each KEY=value line becomes one key
```
cat > team.env <<'EOF'
NAME=payments
SUPPORT_EMAIL=payments-team@example.com
EOF
oc create configmap hello-team --from-env-file=team.env
```

From files. The file name becomes the key, the whole file becomes the value
```
echo "Welcome to hello-microservice, version 1" > welcome.txt
printf 'feature.new-checkout=false\nfeature.dark-mode=true\n' > flags.properties
oc create configmap hello-files --from-file=welcome.txt --from-file=flags.properties
```

From YAML, the form you keep in Git. hello-limits.yaml has `immutable: true` and quoted numbers
```
oc apply -f ~/openshift-dec-2026/Day4/ConfigMaps-hello-microservice-code/openshift/hello-limits.yaml
```

Inspect what you made
```
oc get configmaps
oc get configmap hello-env -o yaml | grep -A3 '^data'
oc extract configmap/hello-files --to=-
```

Try to change the immutable one
```
oc patch configmap hello-limits --type=merge -p '{"data":{"MAX_ITEMS":"100"}}'
```

Expected output
<pre>
NAME                       DATA   AGE
hello-env                  2      48s
hello-files                2      21s
hello-limits               2      6s
hello-team                 2      35s
kube-root-ca.crt           1      9m
openshift-service-ca.crt   1      9m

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
Inject every key of hello-env as a variable. This changes the pod template, so OpenShift rolls out new pods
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

Change the ConfigMap and look at the app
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

Remove all four variables. They would outrank the files you use from the next sections on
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

Note
<pre>
- Env vars are read once, at container start. A changed ConfigMap needs a restart
- In a Deployment YAML, envFrom takes all keys at once:
  see openshift/deployment-envfrom-snippet.yaml
</pre>

#### ConfigMaps as mounted files
Mount hello-files at /etc/hello. Mount welcome.txt a second time with subPath at /opt/app-welcome.txt. Pause the rollout so both changes go out as one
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

Look inside the pod
```
oc exec deploy/hello-microservice -- ls -la /etc/hello
oc exec deploy/hello-microservice -- cat /etc/hello/welcome.txt /opt/app-welcome.txt
```

Change the file in the ConfigMap and watch both copies. Press Ctrl+C once /etc/hello shows version 2
```
oc patch configmap hello-files --type=merge \
    -p '{"data":{"welcome.txt":"Welcome to hello-microservice, version 2\n"}}'
while true; do
    A=$(oc exec deploy/hello-microservice -- cat /etc/hello/welcome.txt)
    B=$(oc exec deploy/hello-microservice -- cat /opt/app-welcome.txt)
    echo "$(date +%T) | $A | $B"; sleep 10
done
```

Expected output
<pre>
drwxrwsrwx. 3 root 1000720000 120 Dec 10 10:12 .
drwxr-xr-x. 1 root root        19 Dec 10 10:12 ..
drwxr-sr-x. 2 root 1000720000  80 Dec 10 10:12 ..2026_12_10_10_12_31.2483117160
lrwxrwxrwx. 1 root root        31 Dec 10 10:12 ..data -> ..2026_12_10_10_12_31.2483117160
lrwxrwxrwx. 1 root root        23 Dec 10 10:12 flags.properties -> ..data/flags.properties
lrwxrwxrwx. 1 root root        18 Dec 10 10:12 welcome.txt -> ..data/welcome.txt

Welcome to hello-microservice, version 1
Welcome to hello-microservice, version 1

10:14:02 | Welcome to hello-microservice, version 1 | Welcome to hello-microservice, version 1
10:14:12 | Welcome to hello-microservice, version 1 | Welcome to hello-microservice, version 1
...
10:15:12 | Welcome to hello-microservice, version 2 | Welcome to hello-microservice, version 1
</pre>

Note
<pre>
- The file under /etc/hello changes within 60 to 90 seconds, with no restart
- The kubelet writes the new data to a new timestamped folder, then swaps the ..data symlink in one step
- A subPath mount binds the real file at pod start and never updates. Use it only for files that change with a restart
- optional: true in YAML lets the pod start when the ConfigMap is missing. Without it: CreateContainerConfigError
</pre>

#### Externalizing application.yaml
Create application.yaml on your workstation
```
cd ~/configmaps-lab
cat > application.yaml <<'EOF'
hello:
  message: "Hello from the external application.yaml"
  environment: shared
EOF
```

Create the ConfigMap in its re-runnable form. It creates the ConfigMap the first time and updates it on every later run
```
oc create configmap hello-config --from-file=application.yaml \
    --dry-run=client -o yaml | oc apply -f -
```

Mount it and point Spring Boot at it, in one rollout
```
oc rollout pause deploy/hello-microservice
oc set volume deploy/hello-microservice --add --name=app-config \
    --type=configmap --configmap-name=hello-config --mount-path=/config
oc set env deploy/hello-microservice SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/config/
oc rollout resume deploy/hello-microservice
oc rollout status deploy/hello-microservice
curl -s http://$HOST/config | jq
```

Expected output
<pre>
configmap/hello-config created
deployment.apps/hello-microservice volume updated
deployment.apps/hello-microservice updated
{
  "message": "Hello from the external application.yaml",
  "environment": "shared",
  "activeProfiles": [],
  "messageSource": "Config resource 'file [/config/application.yaml]' via location 'optional:file:/config/'"
}
</pre>

Note
<pre>
- ADDITIONAL_LOCATION, not LOCATION: LOCATION drops the application.yaml inside the jar,
  including management.server.port, and the readiness probe on 8081 fails
- Trailing / marks a directory, so Spring Boot also finds application-{profile}.yaml there
- optional: lets the app start when the volume is missing, for example on a laptop

Which source wins, lowest to highest:
1. Default value in HelloProperties.java
2. application.yaml inside the jar
3. /config/application.yaml from the ConfigMap
4. /config/application-{profile}.yaml from the ConfigMap
5. Environment variables, for example from oc set env --from=configmap/...
6. Command-line arguments
</pre>

#### Spring profiles per environment
Create the two profile files and add them to the ConfigMap
```
cd ~/configmaps-lab
cat > application-dev.yaml <<'EOF'
hello:
  message: "Hello from DEV"
  environment: dev
EOF
cat > application-prod.yaml <<'EOF'
hello:
  message: "Hello from PROD"
  environment: prod
EOF
oc create configmap hello-config --from-file=application.yaml \
    --from-file=application-dev.yaml --from-file=application-prod.yaml \
    --dry-run=client -o yaml | oc apply -f -
```

Activate dev, then prod
```
oc set env deploy/hello-microservice SPRING_PROFILES_ACTIVE=dev
oc rollout status deploy/hello-microservice
curl -s http://$HOST/config | jq
oc set env deploy/hello-microservice SPRING_PROFILES_ACTIVE=prod
oc rollout status deploy/hello-microservice
curl -s http://$HOST/config | jq
```

Expected output
<pre>
configmap/hello-config configured
{
  "message": "Hello from DEV",
  "environment": "dev",
  "activeProfiles": [
    "dev"
  ],
  "messageSource": "Config resource 'file [/config/application-dev.yaml]' via location 'optional:file:/config/'"
}
{
  "message": "Hello from PROD",
  "environment": "prod",
  "activeProfiles": [
    "prod"
  ],
  "messageSource": "Config resource 'file [/config/application-prod.yaml]' via location 'optional:file:/config/'"
}
</pre>

Note
<pre>
- Same image, different profile. oc get pods -o jsonpath='{..image}' shows the same digest
- Never set spring.profiles.active inside a profile file: Spring Boot refuses to start
- Passwords and tokens go in Secrets, not ConfigMaps
</pre>

#### Reloading configuration by restarting pods
Change the production message and watch the file update while the app keeps the old value
```
cd ~/configmaps-lab
sed -i 's/Hello from PROD"/Hello from PROD v2"/' application-prod.yaml
oc create configmap hello-config --from-file=application.yaml \
    --from-file=application-dev.yaml --from-file=application-prod.yaml \
    --dry-run=client -o yaml | oc apply -f -
sleep 90
oc exec deploy/hello-microservice -- grep message /config/application-prod.yaml
curl -s http://$HOST/; echo
```

Option A, manual restart. Fine for a one-off change
```
oc rollout restart deploy/hello-microservice
oc rollout status deploy/hello-microservice
curl -s http://$HOST/; echo
```

Option B, checksum annotation. The pod template changes only when the ConfigMap data changes, so the same command is safe in every pipeline run
```
sed -i 's/PROD v2/PROD v3/' application-prod.yaml
oc create configmap hello-config --from-file=application.yaml \
    --from-file=application-dev.yaml --from-file=application-prod.yaml \
    --dry-run=client -o yaml | oc apply -f -
HASH=$(oc get configmap hello-config -o jsonpath='{.data}' | sha256sum | cut -c1-12)
oc patch deploy/hello-microservice -p \
    "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"config-hash\":\"$HASH\"}}}}}"
oc rollout status deploy/hello-microservice
curl -s http://$HOST/; echo
```

Run the same two lines again, without changing the ConfigMap
```
HASH=$(oc get configmap hello-config -o jsonpath='{.data}' | sha256sum | cut -c1-12)
oc patch deploy/hello-microservice -p \
    "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"config-hash\":\"$HASH\"}}}}}"
```

Expected output
<pre>
  message: "Hello from PROD v2"
Hello from PROD

deployment.apps/hello-microservice restarted
deployment "hello-microservice" successfully rolled out
Hello from PROD v2

deployment.apps/hello-microservice patched
Hello from PROD v3

deployment.apps/hello-microservice patched (no change)
</pre>

Note
<pre>
- Spring Boot reads /config once, at startup. The file changed, the app did not
- The second patch reports (no change), so no new pods start
- The loop in the second terminal shows no errors during the rollouts
- Helm does the same with a sha256sum checksum annotation; Kustomize adds a hash to the ConfigMap name
</pre>

#### Live reload with /actuator/refresh
Change the message to v4, wait for the file, and refresh. curl runs inside the pod because port 8081 is not reachable from outside
```
cd ~/configmaps-lab
sed -i 's/PROD v3/PROD v4/' application-prod.yaml
oc create configmap hello-config --from-file=application.yaml \
    --from-file=application-dev.yaml --from-file=application-prod.yaml \
    --dry-run=client -o yaml | oc apply -f -
until oc exec deploy/hello-microservice -- grep -q v4 /config/application-prod.yaml; \
    do sleep 10; done
curl -s http://$HOST/; echo
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8081/actuator/refresh; echo
curl -s http://$HOST/; echo
oc get pods -l deployment=hello-microservice
```

Scale to two pods, change to v5, and refresh only one of them
```
oc scale deploy/hello-microservice --replicas=2
oc rollout status deploy/hello-microservice
sed -i 's/PROD v4/PROD v5/' application-prod.yaml
oc create configmap hello-config --from-file=application.yaml \
    --from-file=application-dev.yaml --from-file=application-prod.yaml \
    --dry-run=client -o yaml | oc apply -f -
PODS=$(oc get pods -l deployment=hello-microservice -o name)
for p in $PODS; do
    until oc exec $p -- grep -q v5 /config/application-prod.yaml; do sleep 10; done
done
oc exec $(echo $PODS | cut -d' ' -f1) -- curl -s -X POST localhost:8081/actuator/refresh; echo
for p in $PODS; do echo "$p: $(oc exec $p -- curl -s localhost:8080/)"; done
```

Refresh every pod (same terminal, it uses $PODS)
```
for p in $PODS; do oc exec $p -- curl -s -X POST localhost:8081/actuator/refresh; echo; done
for p in $PODS; do echo "$p: $(oc exec $p -- curl -s localhost:8080/)"; done
```

Expected output
<pre>
Hello from PROD v3
["hello.message"]
Hello from PROD v4
NAME                                  READY   STATUS    RESTARTS   AGE
hello-microservice-6d9f7c8b5d-x2klp   1/1     Running   0          9m

pod/hello-microservice-6d9f7c8b5d-x2klp: Hello from PROD v5
pod/hello-microservice-6d9f7c8b5d-q8w4n: Hello from PROD v4

["hello.message"]
[]
pod/hello-microservice-6d9f7c8b5d-x2klp: Hello from PROD v5
pod/hello-microservice-6d9f7c8b5d-q8w4n: Hello from PROD v5
</pre>

Note
<pre>
- Refresh returns the changed keys, and [] for a pod that is already current
- Refresh changes: @ConfigurationProperties beans, @RefreshScope beans, logging.level.*
- Refresh does not change: plain @Value singletons, server.port, thread pools, open DB pools, env vars
- Every pod must be refreshed, after the kubelet updates the file. Spring Cloud Bus or Spring Cloud Kubernetes does this in production
- Keep refresh off the public Route. Here it listens on 8081 only
</pre>

#### Optional: automatic reload with Spring Cloud Kubernetes
Add spring-cloud-starter-kubernetes-client-config to pom.xml, inside the first `</dependencies>`. The BOM supplies version 5.0.5
```
cd ~/spring-ms
sed -i '0,/<\/dependencies>/s##  <dependency>\n      <groupId>org.springframework.cloud</groupId>\n      <artifactId>spring-cloud-starter-kubernetes-client-config</artifactId>\n    </dependency>\n  </dependencies>#' pom.xml
grep -B1 -A1 kubernetes-client-config pom.xml
```

Rebuild from ~/spring-ms. The image trigger from oc new-app rolls out the new image
```
cd ~/spring-ms
oc start-build hello-microservice --from-dir=. --follow
oc rollout status deploy/hello-microservice
```

Create a service account that may read ConfigMaps, and a ConfigMap named after spring.application.name
```
oc create serviceaccount hello-sa
oc policy add-role-to-user view -z hello-sa
oc create configmap hello-microservice \
    --from-literal=hello.message="Hello from Spring Cloud Kubernetes" \
    --from-literal=hello.environment=k8s-api
```

Switch the Deployment over. Remove the file location and the profile so only the API-based source sets hello.message
```
oc rollout pause deploy/hello-microservice
oc set serviceaccount deploy/hello-microservice hello-sa
oc set env deploy/hello-microservice \
    SPRING_CONFIG_IMPORT=kubernetes: \
    SPRING_CLOUD_KUBERNETES_RELOAD_ENABLED=true \
    SPRING_CONFIG_ADDITIONAL_LOCATION- SPRING_PROFILES_ACTIVE-
oc rollout resume deploy/hello-microservice
oc rollout status deploy/hello-microservice
curl -s http://$HOST/config | jq
```

Change the ConfigMap and only watch. No restart, no refresh call
```
oc patch configmap hello-microservice --type=merge \
    -p '{"data":{"hello.message":"Changed live by Spring Cloud Kubernetes"}}'
sleep 15
PODS=$(oc get pods -l deployment=hello-microservice -o name)
for p in $PODS; do echo "$p: $(oc exec $p -- curl -s localhost:8080/)"; done
oc logs deploy/hello-microservice | grep -i reload
```

Expected output
<pre>
serviceaccount/hello-sa created
clusterrole.rbac.authorization.k8s.io/view added: "hello-sa"
configmap/hello-microservice created
{
  "message": "Hello from Spring Cloud Kubernetes",
  "environment": "k8s-api",
  "activeProfiles": [
    "kubernetes"
  ],
  "messageSource": "composite-configmap"
}

pod/hello-microservice-7b6c9d4f8-h5tzq: Changed live by Spring Cloud Kubernetes
pod/hello-microservice-7b6c9d4f8-m2rvd: Changed live by Spring Cloud Kubernetes
</pre>

Note
<pre>
- Spring Cloud Kubernetes reads the ConfigMap from the API server, no volume
- It adds the kubernetes profile when it runs in a cluster
- Reload is deprecated upstream (use the Configuration Watcher in production), but still works in 5.0.5
- SPRING_CLOUD_KUBERNETES_RELOAD_MODE=polling re-reads every 15 seconds instead of watching
</pre>

#### Compare the reload options
<pre>
oc rollout restart
- Restarts pods (rolling), picks up env vars
- Needs nothing
- One-off changes, the safe default

Checksum annotation
- Restarts pods (rolling), picks up env vars
- Needs a pipeline, Helm or Kustomize
- GitOps and CI: config changes roll out like code changes

Mounted file + /actuator/refresh
- No restart, env vars not updated
- Needs Actuator, Spring Cloud Context, something that calls every pod after the kubelet sync
- Feature flags, messages, limits, log levels

Spring Cloud Kubernetes reload
- No restart, env vars not updated
- Needs the starter and the view role for the pod's service account
- Many pods that should all reload within seconds; note the deprecation
</pre>

#### Clean up
```
oc delete project jegan
rm -rf ~/configmaps-lab
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
oc get project jegan
```

Expected output
<pre>
project.project.openshift.io "jegan" deleted
Error from server (NotFound): namespaces "jegan" not found
</pre>

Note
<pre>
- Deleting a project takes a minute or two. The while loop waits until it is gone
- If it stays in Terminating, use the finalizer command in the Troubleshooting lab
- Keep ~/spring-ms. The Secrets and Vault lab starts from it
</pre>


## Lab - Secrets and Vault

Note
<pre>
- Trainer project is jegan. Replace jegan with your Linux user everywhere, including Vault paths and role names
- App code: ~/spring-ms. Lab files: ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code
- Sections marked ADMIN need cluster-admin and run once per cluster, the day before class. Trainees skip them
- Vault runs in dev mode with root token "root": fine for a classroom, never anywhere else
- The app has a /secret endpoint. It never shows the password, only a fingerprint (first 8 hex of its SHA-256)
- Same password, same fingerprint. Passw0rd-v1 = 0ceca767, Vault-Passw0rd-v1 = a53fdf62
</pre>

Topics
<pre>
1. Secrets overview
2. Secrets as environment variables and mounted files   -> hello-microservice
3. HashiCorp Vault overview
4. Vault Kubernetes authentication
5. External Secrets Operator                             -> hello-eso
6. Vault Secrets Operator                                -> hello-vso
7. Vault Agent Injector                                  -> hello-agent
8. Spring Cloud Vault                                    -> hello-scv
9. Secret rotation                                       -> all five
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - install HashiCorp Vault with Helm
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update
helm install vault hashicorp/vault --version 0.35.0 \
    --namespace vault --create-namespace \
    --set global.openshift=true \
    --set server.dev.enabled=true \
    --set server.dev.devRootToken=root
oc -n vault wait --for=condition=Ready pod/vault-0 --timeout=300s
oc -n vault get pods
```

Expected output
<pre>
pod/vault-0 condition met
NAME                                    READY   STATUS    RESTARTS   AGE
vault-0                                 1/1     Running   0          45s
vault-agent-injector-6f9c8d7b5c-2xkpl   1/1     Running   0          45s
</pre>

#### ADMIN - enable Kubernetes authentication in Vault
```
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault auth enable kubernetes
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault write auth/kubernetes/config \
    kubernetes_host=https://kubernetes.default.svc:443
```

Expected output
<pre>
Success! Enabled kubernetes auth method at: kubernetes/
Success! Data written to: auth/kubernetes/config
</pre>

#### ADMIN - install the External Secrets Operator
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc create namespace external-secrets-operator
oc apply -f admin/external-secrets-operator.yaml
until oc -n external-secrets-operator get csv 2>/dev/null | grep -q Succeeded; do sleep 10; done
oc apply -f admin/externalsecretsconfig.yaml
until oc -n external-secrets get deploy external-secrets-webhook >/dev/null 2>&1; do sleep 5; done
oc -n external-secrets wait --for=condition=Available deploy --all --timeout=300s
```

Expected output
<pre>
namespace/external-secrets-operator created
operatorgroup.operators.coreos.com/external-secrets-operator created
subscription.operators.coreos.com/openshift-external-secrets-operator created
externalsecretsconfig.operator.openshift.io/cluster created
deployment.apps/external-secrets condition met
deployment.apps/external-secrets-cert-controller condition met
deployment.apps/external-secrets-webhook condition met
</pre>

#### ADMIN - install the Vault Secrets Operator
admin/vault-secrets-operator.yaml uses channel stable. If the first command prints another channel, edit the file first
```
oc get packagemanifest vault-secrets-operator -n openshift-marketplace \
    -o jsonpath='{.status.defaultChannel}{"\n"}'
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f admin/vault-secrets-operator.yaml
until oc -n openshift-operators get csv 2>/dev/null | grep vault | grep -q Succeeded; do sleep 10; done
oc get crd vaultstaticsecrets.secrets.hashicorp.com
```

Expected output
<pre>
stable
subscription.operators.coreos.com/vault-secrets-operator created
NAME                                       CREATED AT
vaultstaticsecrets.secrets.hashicorp.com   2026-12-10T15:40:12Z
</pre>

## Lab steps

#### Prepare the app and deploy it
Fresh clone, then copy in the solution files: DbProperties.java, SecretController.java (/secret), Spring Cloud Vault in pom.xml (off until topic 8) and the configtree import of /etc/secrets/ in application.yaml
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026
git pull
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/solution
cp pom.xml Dockerfile ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/application.yaml ~/spring-ms/src/main/resources/
```

Log in, create the project, build and deploy. oc login asks for your password
```
oc login -u kubeadmin -p M5wF7-CwiWW-Xuofx-eWA5p --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc delete project jegan --ignore-not-found
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
oc new-project jegan

cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc set probe deploy/hello-microservice --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/secret; echo
```

Expected output
<pre>
...
Push successful
...
deployment "hello-microservice" successfully rolled out
{"username":"not-set","passwordFingerprint":"f2ad4f69","passwordSource":"default in DbProperties.java"}
</pre>

Note
<pre>
- No Secret yet, so the app shows the defaults from DbProperties.java
- -c hello-microservice picks the app container. Every Deployment in this lab runs the same image,
  so the app container is always called hello-microservice. From topic 7 on, a pod has two containers
</pre>

#### 1. Secrets overview
Create a Secret, look at it, and decode it
```
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1
oc get secrets
oc get secret hello-db -o jsonpath='{.data}'; echo
oc extract secret/hello-db --to=-
```

Who may read it? You may. The default service account, which every pod runs as, may not
```
oc auth can-i get secrets
oc auth can-i get secrets --as=system:serviceaccount:jegan:default
```

Expected output
<pre>
secret/hello-db created
NAME                       TYPE                                  DATA   AGE
builder-dockercfg-x7k2m    kubernetes.io/dockercfg               1      6m
default-dockercfg-q9t4z    kubernetes.io/dockercfg               1      6m
deployer-dockercfg-h2n8c   kubernetes.io/dockercfg               1      6m
hello-db                   kubernetes.io/basic-auth              2      5s
{"password":"UGFzc3cwcmQtdjE=","username":"aGVsbG9fYXBw"}
# password
Passw0rd-v1
# username
hello_app
yes
no
</pre>

Note
<pre>
- base64 is encoding, not encryption. Anyone who can read the Secret can read the password
- basic-auth makes the API server insist on the keys username and password
- The three dockercfg Secrets are OpenShift's own registry logins, one per service account
</pre>

#### 2. Secrets as environment variables and mounted files
As environment variables. --prefix=DB_ gives DB_USERNAME and DB_PASSWORD, which Spring Boot reads as db.username and db.password
```
oc set env deploy/hello-microservice --from=secret/hello-db --prefix=DB_
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/secret; echo
oc exec deploy/hello-microservice -- env | grep ^DB_
```

As mounted files. Remove the variables and mount the Secret at /etc/secrets/db. /etc/secrets/db/password becomes db.password
```
oc set env deploy/hello-microservice DB_USERNAME- DB_PASSWORD-
oc set volume deploy/hello-microservice --add --name=db --type=secret \
    --secret-name=hello-db --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/secret; echo
oc exec deploy/hello-microservice -- ls -lL /etc/secrets/db
```

Expected output
<pre>
deployment.apps/hello-microservice updated
deployment "hello-microservice" successfully rolled out
{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"systemEnvironment"}
DB_PASSWORD=Passw0rd-v1
DB_USERNAME=hello_app

deployment.apps/hello-microservice updated
deployment.apps/hello-microservice volume updated
deployment "hello-microservice" successfully rolled out
{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"Config tree '/etc/secrets'"}
total 8
-r--r-----. 1 root 1000720000 11 Dec 10 10:21 password
-r--r-----. 1 root 1000720000  9 Dec 10 10:21 username
</pre>

Note
<pre>
Environment variables: anyone who can oc exec sees them, and they never change after a Secret update
Mounted files: kept in memory (tmpfs), and the kubelet updates them within about a minute
</pre>

#### 3. HashiCorp Vault overview
Start a pod with the vault CLI in your project. Every vault command runs inside it with oc exec
```
oc run vault-cli --image=docker.io/hashicorp/vault:2.2.2 \
    --env=VAULT_ADDR=http://vault.vault.svc:8200 --env=VAULT_TOKEN=root \
    --command -- sleep infinity
oc wait --for=condition=Ready pod/vault-cli --timeout=120s
oc exec vault-cli -- vault status
```

Write a secret under your own user name, read it, then change it and read both versions
```
oc exec vault-cli -- vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v1
oc exec vault-cli -- vault kv get secret/jegan/hello
oc exec vault-cli -- vault kv patch secret/jegan/hello password=Typo-Oops
oc exec vault-cli -- vault kv get -version=1 -field=password secret/jegan/hello; echo
oc exec vault-cli -- vault kv get -version=2 -field=password secret/jegan/hello; echo
```

Put version 1 back. It becomes version 3
```
oc exec vault-cli -- vault kv rollback -version=1 secret/jegan/hello
oc exec vault-cli -- vault kv get -field=password secret/jegan/hello; echo
```

Expected output
<pre>
pod/vault-cli condition met
Key             Value
---             -----
Sealed          false
Version         2.2.2
...
====== Secret Path ======
secret/data/jegan/hello
...
====== Data ======
Key         Value
---         -----
password    Vault-Passw0rd-v1
username    hello_app
...
Vault-Passw0rd-v1
Typo-Oops
...
version            3
...
Vault-Passw0rd-v1
</pre>

Note
<pre>
- secret/ is a KV version 2 engine: key-value data with versions
- The real path is secret/data/jegan/hello. The CLI hides data/, but policies must include it
- Policy: which paths a token may read or write. Everything not granted is denied
</pre>

#### 4. Vault Kubernetes authentication
A pod logs in to Vault with its service account token. Create the service account, a policy that may only read your secret, and a role that ties them together
```
oc create serviceaccount hello-vault
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc exec -i vault-cli -- vault policy write jegan-hello-read - < vault/hello-read-policy.hcl
oc exec vault-cli -- vault write auth/kubernetes/role/jegan-hello \
    bound_service_account_names=hello-vault \
    bound_service_account_namespaces=jegan \
    token_policies=jegan-hello-read \
    token_ttl=1h
```

Log in as a pod would, with a token for hello-vault, and read the secret with the Vault token you get back
```
JWT=$(oc create token hello-vault)
VT=$(oc exec vault-cli -- vault write -field=token auth/kubernetes/login role=jegan-hello jwt=$JWT)
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv get -field=username secret/jegan/hello; echo
```

The same token may not write, and the default service account may not log in at all
```
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv put secret/jegan/hello password=hacked
oc exec vault-cli -- vault write auth/kubernetes/login role=jegan-hello \
    jwt=$(oc create token default)
```

Expected output
<pre>
serviceaccount/hello-vault created
Success! Uploaded policy: jegan-hello-read
Success! Data written to: auth/kubernetes/role/jegan-hello
hello_app
Error writing data to secret/data/jegan/hello: Error making API request.
...
Code: 403. Errors:
* permission denied
Error writing data to auth/kubernetes/login: Error making API request.
...
* service account name not authorized
</pre>

Note
<pre>
pod (SA hello-vault) --token--> Vault --TokenReview--> API server: "valid, jegan/hello-vault"
Vault checks role jegan-hello: service account and namespace match? yes
pod <--Vault token, policy jegan-hello-read, valid 1h--

- A warning about "audience" when you create the role is harmless here
</pre>

#### 5. External Secrets Operator
ESO copies Vault data into a normal Kubernetes Secret. Create the SecretStore (where Vault is, how to log in) and the ExternalSecret (which fields go into the Secret hello-db-eso). Wait for each to be Ready
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f eso-secretstore.yaml
oc wait --for=condition=Ready secretstore/vault --timeout=120s
oc apply -f eso-externalsecret.yaml
oc wait --for=condition=Ready externalsecret/hello-db-eso --timeout=120s
oc extract secret/hello-db-eso --to=-
```

The Secret exists now. Create hello-eso and mount it, exactly as in topic 2
```
oc create deployment hello-eso \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-eso --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-eso --add --name=db --type=secret \
    --secret-name=hello-db-eso --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-eso
oc exec deploy/hello-eso -c hello-microservice -- curl -s localhost:8080/secret; echo
```

Expected output
<pre>
secretstore.external-secrets.io/vault created
secretstore.external-secrets.io/vault condition met
externalsecret.external-secrets.io/hello-db-eso created
externalsecret.external-secrets.io/hello-db-eso condition met
# password
Vault-Passw0rd-v1
# username
hello_app
deployment.apps/hello-eso created
deployment.apps/hello-eso probes updated
deployment.apps/hello-eso volume updated
deployment "hello-eso" successfully rolled out
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"Config tree '/etc/secrets'"}
</pre>

Note
<pre>
- Same app, same mount as topic 2. Only the origin of the Secret changed
- Create the Secret before the Deployment. A pod that mounts a missing Secret waits in ContainerCreating
</pre>

#### 6. Vault Secrets Operator
VSO does the same as ESO, and can restart the app when the secret changes. Apply the connection, the auth and the VaultStaticSecret, then wait for the Secret hello-db-vso
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f vso-connection-auth.yaml
oc apply -f vso-vaultstaticsecret.yaml
until oc get secret hello-db-vso >/dev/null 2>&1; do sleep 3; done
oc extract secret/hello-db-vso --keys=password --to=-
```

Create hello-vso and mount the Secret
```
oc create deployment hello-vso \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-vso --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-vso --add --name=db --type=secret \
    --secret-name=hello-db-vso --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-vso
oc exec deploy/hello-vso -c hello-microservice -- curl -s localhost:8080/secret; echo
```

Expected output
<pre>
vaultconnection.secrets.hashicorp.com/vault created
vaultauth.secrets.hashicorp.com/hello-vso created
vaultstaticsecret.secrets.hashicorp.com/hello-db-vso created
# password
Vault-Passw0rd-v1
deployment.apps/hello-vso created
deployment.apps/hello-vso probes updated
deployment.apps/hello-vso volume updated
deployment "hello-vso" successfully rolled out
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"Config tree '/etc/secrets'"}
</pre>

Note
<pre>
- rolloutRestartTargets in vso-vaultstaticsecret.yaml names hello-vso: VSO restarts it on every change (topic 9)
- If the Secret never appears: oc describe vaultstaticsecret hello-db-vso shows the error under Events
</pre>

#### 7. Vault Agent Injector
No Kubernetes Secret this time. A sidecar logs in to Vault and writes application.properties into the pod. Create hello-agent, run it as hello-vault, point Spring Boot at /vault/secrets/ and add the agent annotations
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc create deployment hello-agent \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-agent --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set serviceaccount deploy/hello-agent hello-vault
oc set env deploy/hello-agent SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/vault/secrets/
oc patch deploy/hello-agent --patch-file=hello-agent-patch.yaml
oc rollout status deploy/hello-agent
oc exec deploy/hello-agent -c hello-microservice -- curl -s localhost:8080/secret; echo
```

Look inside the pod
```
oc get pods -l app=hello-agent
oc exec deploy/hello-agent -c hello-microservice -- cat /vault/secrets/application.properties
```

Expected output
<pre>
deployment.apps/hello-agent created
deployment.apps/hello-agent probes updated
deployment.apps/hello-agent serviceaccount updated
deployment.apps/hello-agent updated
deployment.apps/hello-agent patched
deployment "hello-agent" successfully rolled out
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"Config resource 'file [/vault/secrets/application.properties]' via location 'optional:file:/vault/secrets/'"}
NAME                           READY   STATUS    RESTARTS   AGE
hello-agent-5c7d9f6b8-kq2rz    2/2     Running   0          40s
db.username=hello_app
db.password=Vault-Passw0rd-v1
</pre>

Note
<pre>
- 2/2: your app plus the vault-agent sidecar. oc get secrets shows no new Secret
- If READY shows 1/1, the injector did not run: check the annotations with oc get deploy hello-agent -o yaml
</pre>

#### 8. Spring Cloud Vault
The app logs in to Vault itself. Create hello-scv, run it as hello-vault and switch Spring Cloud Vault on. None of these values is secret
```
oc create deployment hello-scv \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-scv --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set serviceaccount deploy/hello-scv hello-vault
oc set env deploy/hello-scv \
    SPRING_CLOUD_VAULT_ENABLED=true \
    SPRING_CLOUD_VAULT_URI=http://vault.vault.svc:8200 \
    SPRING_CLOUD_VAULT_AUTHENTICATION=KUBERNETES \
    SPRING_CLOUD_VAULT_KUBERNETES_ROLE=jegan-hello \
    SPRING_CLOUD_VAULT_FAIL_FAST=true \
    SPRING_CONFIG_IMPORT=vault://secret/jegan/hello \
    'DB_USERNAME=${username}' 'DB_PASSWORD=${password}'
oc rollout status deploy/hello-scv
oc exec deploy/hello-scv -c hello-microservice -- curl -s localhost:8080/secret; echo
```

Expected output
<pre>
deployment "hello-scv" successfully rolled out
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"systemEnvironment -> secret/jegan/hello"}
</pre>

Note
<pre>
- DB_PASSWORD holds only the text ${password}. Spring Cloud Vault fills it from Vault at startup
- The single quotes stop your shell from expanding ${password}
- FAIL_FAST=true: if the Vault login fails, the pod crashes instead of starting without a password
</pre>

#### 9. Secret rotation
Print every Deployment's fingerprint. All five show the old passwords
```
for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    echo "$d $(oc exec deploy/$d -c hello-microservice -- curl -s localhost:8080/secret \
        | jq -r .passwordFingerprint)"
done
```

Change both passwords: version 2 in Vault, and the plain Kubernetes Secret
```
oc exec vault-cli -- vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v2
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v2 \
    --dry-run=client -o yaml | oc apply -f -
```

Wait two minutes, do nothing else, and print again
```
sleep 120
for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    echo "$d $(oc exec deploy/$d -c hello-microservice -- curl -s localhost:8080/secret \
        | jq -r .passwordFingerprint)"
done
```

Three apps still have the old password in memory. Ask them to reload with /actuator/refresh, then print again
```
for d in hello-microservice hello-eso hello-scv; do
    oc exec deploy/$d -c hello-microservice -- curl -s -X POST localhost:8081/actuator/refresh; echo
done
for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    echo "$d $(oc exec deploy/$d -c hello-microservice -- curl -s localhost:8080/secret \
        | jq -r .passwordFingerprint)"
done
```

Expected output
<pre>
hello-microservice 0ceca767
hello-eso a53fdf62
hello-vso a53fdf62
hello-agent a53fdf62
hello-scv a53fdf62

secret/hello-db configured

# after two minutes
hello-microservice 0ceca767
hello-eso a53fdf62
hello-vso bd710218
hello-agent bd710218
hello-scv a53fdf62

["db.password"]
["db.password"]
["password"]
hello-microservice 5ecad083
hello-eso bd710218
hello-vso bd710218
hello-agent bd710218
hello-scv bd710218
</pre>

Note
<pre>
New fingerprints: Vault-Passw0rd-v2 = bd710218, Passw0rd-v2 = 5ecad083

Who changed by itself, and why
- hello-vso    : VSO restarted the pods (rolloutRestartTargets)
- hello-agent  : the agent rewrote the file and called /actuator/refresh
- hello-microservice, hello-eso : the file changed, but the app keeps values in memory until a refresh or restart
- hello-scv    : reads Vault only at startup, until a refresh

Which one to use
- Kubernetes Secret         : few secrets, one cluster
- External Secrets Operator : many secret stores (Vault, AWS, Azure, GCP) behind one API
- Vault Secrets Operator    : Vault only, built-in restart on change
- Vault Agent Injector      : secrets must never be stored in etcd
- Spring Cloud Vault        : Spring apps, no extra operator
</pre>

#### Clean up
```
oc exec vault-cli -- vault kv metadata delete secret/jegan/hello
oc exec vault-cli -- vault delete auth/kubernetes/role/jegan-hello
oc exec vault-cli -- vault policy delete jegan-hello-read
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

Expected output
<pre>
Success! Data deleted (if it existed) at: secret/metadata/jegan/hello
Success! Data deleted (if it existed) at: auth/kubernetes/role/jegan-hello
Success! Deleted policy: jegan-hello-read
project.project.openshift.io "jegan" deleted
</pre>

#### ADMIN - after the last class, remove the shared pieces
```
helm uninstall vault -n vault && oc delete project vault
oc delete externalsecretsconfig cluster
oc -n external-secrets-operator delete subscription openshift-external-secrets-operator
oc -n openshift-operators delete subscription vault-secrets-operator
oc get csv -A | grep -Ei 'external-secrets|vault'
```

Note
<pre>
- Delete the CSVs the last command lists: oc -n NAMESPACE delete csv NAME
- If a project stays in Terminating, use the finalizer command in the Troubleshooting lab
</pre>

## Lab - Using Certificates in Applications

Note
<pre>
- Replace jegan with your Linux user everywhere
- Lab files: ~/openshift-dec-2026/Day4/Certificates-TLS-hello-microservice-code
- ADMIN sections need cluster-admin and run once per cluster. Trainees skip them
- The app has two endpoints:
  /tls  shows the TLS details of the request it received
  /call calls HELLO_DOWNSTREAM_URL using the SSL bundle in HELLO_DOWNSTREAM_SSL_BUNDLE
</pre>

## ADMIN - trainer setup, once per cluster

#### ADMIN - install the cert-manager Operator
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day4/Certificates-TLS-hello-microservice-code/openshift
oc create namespace cert-manager-operator
oc apply -f admin/cert-manager-operator.yaml
until oc -n cert-manager-operator get csv 2>/dev/null | grep -q Succeeded; do sleep 10; done
until oc -n cert-manager get deploy cert-manager-webhook >/dev/null 2>&1; do sleep 5; done
oc -n cert-manager wait --for=condition=Available deploy --all --timeout=300s
```

Expected output
<pre>
deployment.apps/cert-manager condition met
deployment.apps/cert-manager-cainjector condition met
deployment.apps/cert-manager-webhook condition met
</pre>

## Lab steps

#### Prepare - build the app
Fresh clone, then copy in the solution: /tls, /call and the SSL bundle profiles
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Certificates-TLS-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
```

Expected output
<pre>
...
Push successful
</pre>

#### 1. TLS Secrets
Make a CA and a server certificate for the Service hello-server
```
mkdir -p ~/tls-lab && cd ~/tls-lab
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -keyout ca.key -out ca.crt \
    -subj "/CN=Lab CA" -addext "basicConstraints=critical,CA:TRUE"
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=hello-server"
printf "subjectAltName=DNS:hello-server,DNS:localhost\n" > server.ext
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 \
    -extfile server.ext -out server.crt
```

Store the certificate and key in a TLS Secret. The CA certificate is public: put it in a ConfigMap
```
cd ~/tls-lab
oc create secret tls hello-server-cert --cert=server.crt --key=server.key
oc create configmap lab-ca --from-file=ca.crt
oc get secret hello-server-cert
```

Expected output
<pre>
secret/hello-server-cert created
configmap/lab-ca created
NAME                TYPE                DATA   AGE
hello-server-cert   kubernetes.io/tls   2      1s
</pre>

#### 2. Enabling HTTPS in Spring Boot using SSL Bundles
The tls profile serves HTTPS on 8443 with the SSL bundle "server", which reads /etc/tls/server/tls.crt and tls.key
```
oc create deployment hello-server \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-server --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-server --add --type=secret --secret-name=hello-server-cert \
    --mount-path=/etc/tls/server
oc set env deploy/hello-server SPRING_PROFILES_ACTIVE=tls
oc rollout status deploy/hello-server
oc create service clusterip hello-server --tcp=8443:8443
oc exec deploy/hello-server -c hello-microservice -- curl -sk https://localhost:8443/tls; echo
```

Expected output
<pre>
deployment "hello-server" successfully rolled out
service/hello-server created
{"secure":true,"protocol":"TLSv1.3","clientCertificate":null,"serverCertificate":{"subject":"CN=hello-server","issuer":"CN=Lab CA",...}}
</pre>

#### 3. Calling HTTPS and mTLS Services from Spring Boot
HTTPS: hello-client calls hello-server with the bundle ca-trust, which trusts the CA in /etc/tls/ca
```
oc create deployment hello-client \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-client --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-client --add --type=configmap --configmap-name=lab-ca \
    --mount-path=/etc/tls/ca
oc set env deploy/hello-client SPRING_PROFILES_ACTIVE=client \
    HELLO_DOWNSTREAM_URL=https://hello-server:8443/tls HELLO_DOWNSTREAM_SSL_BUNDLE=ca-trust
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, error}'
```

mTLS: make a client certificate for hello-client
```
cd ~/tls-lab
openssl req -newkey rsa:2048 -nodes -keyout client.key -out client.csr -subj "/CN=hello-client"
openssl x509 -req -in client.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 \
    -out client.crt
oc create secret tls hello-client-cert --cert=client.crt --key=client.key
```

The mtls profile makes hello-server demand a client certificate. The bundle mtls-client sends hello-client's certificate
```
oc set volume deploy/hello-server --add --type=configmap --configmap-name=lab-ca \
    --mount-path=/etc/tls/ca
oc set env deploy/hello-server SPRING_PROFILES_ACTIVE=tls,mtls
oc rollout status deploy/hello-server

oc set volume deploy/hello-client --add --type=secret --secret-name=hello-client-cert \
    --mount-path=/etc/tls/client
oc set env deploy/hello-client SPRING_PROFILES_ACTIVE=client,client-cert \
    HELLO_DOWNSTREAM_SSL_BUNDLE=mtls-client
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, client: .response.clientCertificate.subject}'
```

Expected output
<pre>
{"sslBundle":"ca-trust","status":200,"error":null}
...
{"sslBundle":"mtls-client","status":200,"client":"CN=hello-client"}
</pre>

#### 4. Trusting Internal CA Certificates
Remove the bundle. The JVM then uses its default trust store, which knows public CAs only
```
oc set env deploy/hello-client HELLO_DOWNSTREAM_SSL_BUNDLE-
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, error}'
```

Put the bundle back: its truststore holds the internal CA
```
oc set env deploy/hello-client HELLO_DOWNSTREAM_SSL_BUNDLE=mtls-client
oc rollout status deploy/hello-client
oc exec deploy/hello-client -c hello-microservice -- curl -s localhost:8080/call \
    | jq -c '{sslBundle, status, error}'
```

Expected output
<pre>
{"sslBundle":"none (JVM default trust store)","status":null,"error":"SunCertPathBuilderException: unable to find valid certification path to requested target"}
...
{"sslBundle":"mtls-client","status":200,"error":null}
</pre>

#### 5. OpenShift Service CA Certificates
Annotate a Service and OpenShift creates a certificate Secret for it. Wait for the Secret before the Deployment uses it
```
oc create service clusterip hello-https --tcp=8443:8443
oc annotate service hello-https \
    service.beta.openshift.io/serving-cert-secret-name=hello-https-tls
until oc get secret hello-https-tls >/dev/null 2>&1; do sleep 3; done

oc create deployment hello-https \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-https --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-https --add --type=secret --secret-name=hello-https-tls \
    --mount-path=/etc/tls/server
oc set env deploy/hello-https SPRING_PROFILES_ACTIVE=tls
oc rollout status deploy/hello-https
```

Every pod already trusts the service CA through service-ca.crt. No -k needed
```
oc exec deploy/hello-https -c hello-microservice -- curl -s \
    --cacert /var/run/secrets/kubernetes.io/serviceaccount/service-ca.crt \
    https://hello-https.jegan.svc:8443/tls | jq -c .serverCertificate
```

Expected output
<pre>
deployment "hello-https" successfully rolled out
{"subject":"CN=hello-https.jegan.svc","issuer":"CN=openshift-service-serving-signer@1764950400",...}
</pre>

Note
<pre>
The certificate names hello-https.jegan.svc, not hello-https. Use the full name
</pre>

#### 6. Re-encrypt Routes with Service CA
The router ends TLS from the browser, then opens a new TLS connection to the pod. It trusts the service CA by itself
```
oc create route reencrypt hello-https --service=hello-https --port=8443
H=$(oc get route hello-https -o jsonpath='{.spec.host}')
curl -sk https://$H/tls | jq -c '{secure, server: .serverCertificate.subject}'
```

Expected output
<pre>
route.route.openshift.io/hello-https created
{"secure":true,"server":"CN=hello-https.jegan.svc"}
</pre>

Note
<pre>
- secure: true means the router to pod hop is encrypted too
- -k skips the check of the router's own certificate
</pre>

#### 7. cert-manager Operator
Create a CA Issuer, then ask it for a certificate. cert-manager writes it to the Secret hello-cm-server-tls
```
cd ~/openshift-dec-2026/Day4/Certificates-TLS-hello-microservice-code/openshift
oc apply -f cert-manager-ca-issuer.yaml
oc wait --for=condition=Ready issuer/lab-ca --timeout=120s
oc apply -f cert-manager-certificates.yaml
oc wait --for=condition=Ready certificate/hello-cm-server --timeout=120s
```

Run the app with it. The Secret also holds ca.crt, so the pod can check its own certificate
```
oc create service clusterip hello-cm --tcp=8443:8443
oc create deployment hello-cm \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-cm --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-cm --add --type=secret --secret-name=hello-cm-server-tls \
    --mount-path=/etc/tls/server
oc set env deploy/hello-cm SPRING_PROFILES_ACTIVE=tls
oc rollout status deploy/hello-cm
oc exec deploy/hello-cm -c hello-microservice -- curl -s --cacert /etc/tls/server/ca.crt \
    https://hello-cm:8443/tls | jq -c .serverCertificate
```

Expected output
<pre>
issuer.cert-manager.io/lab-ca condition met
certificate.cert-manager.io/hello-cm-server condition met
...
deployment "hello-cm" successfully rolled out
{"subject":"","issuer":"CN=cert-manager Lab CA","serial":"...","notAfter":"..."}
</pre>

#### 8. Certificate Rotation
Note the serial, then delete the Secret. cert-manager issues a new certificate and Spring Boot reloads it, with no restart
```
oc exec deploy/hello-cm -c hello-microservice -- curl -sk https://localhost:8443/tls \
    | jq -r .serverCertificate.serial
oc delete secret hello-cm-server-tls
until oc get secret hello-cm-server-tls >/dev/null 2>&1; do sleep 3; done
sleep 120
oc exec deploy/hello-cm -c hello-microservice -- curl -sk https://localhost:8443/tls \
    | jq -r .serverCertificate.serial
oc get pods -l app=hello-cm
```

Expected output
<pre>
6d3f0a91c2b84e57a1f3
secret "hello-cm-server-tls" deleted
1b97e4c05f2a6d83c4e9
NAME                        READY   STATUS    RESTARTS   AGE
hello-cm-6b9f7d8c4d-p4xzq   1/1     Running   0          5m
</pre>

Note
<pre>
- New serial, RESTARTS 0: the kubelet updated the mounted files and reload-on-update reloaded them
- cert-manager renews by itself before expiry. Service CA certificates (topic 5) renew the same way
</pre>

#### Clean up
```
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
rm -rf ~/tls-lab
```

#### ADMIN - after the last class, remove cert-manager
```
oc -n cert-manager-operator delete subscription openshift-cert-manager-operator
oc -n cert-manager-operator delete csv \
    -l operators.coreos.com/openshift-cert-manager-operator.cert-manager-operator
oc delete project cert-manager-operator cert-manager
```

## Lab - Probes and Health Checks

Note
<pre>
- Replace jegan with your Linux user everywhere
- Lab files: ~/openshift-dec-2026/Day4/Probes-Health-Checks-hello-microservice-code
- No ADMIN setup: everything runs in your own project
- The app has classroom switches (never ship them):
  POST /probe/liveness/break     liveness goes DOWN
  POST /probe/readiness/off|on   readiness goes DOWN or UP
  POST /probe/downstream/down|up a fake dependency goes DOWN or UP
  GET  /slow?seconds=10          a request that takes 10 seconds
  HELLO_STARTUP_DELAY=60s        the app takes 60 seconds to start
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution: the switches above and the health groups in application.yaml
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Probes-Health-Checks-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

```
oc login -u kubeadmin -p M5wF7-CwiWW-Xuofx-eWA5p --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc rollout status deploy/hello-microservice
oc get pods -l deployment=hello-microservice
```

Expected output
<pre>
...
Push successful
...
deployment "hello-microservice" successfully rolled out
NAME                                  READY   STATUS    RESTARTS   AGE
hello-microservice-7d9c6b5f4b-x2kqp   1/1     Running   0          20s
</pre>

Note
<pre>
No probes yet: the pod is Ready the moment the container starts, even before Spring Boot is up
</pre>

#### 1. Liveness Probe
Liveness answers "is the app still alive?". If it fails 3 times, the kubelet restarts the container
```
oc set probe deploy/hello-microservice --liveness \
    --get-url=http://:8081/actuator/health/liveness \
    --initial-delay-seconds=30 --period-seconds=5 --failure-threshold=3
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/liveness/break; echo
sleep 30
oc get pods -l deployment=hello-microservice
```

Expected output
<pre>
deployment "hello-microservice" successfully rolled out
{"pod":"hello-microservice-5f8d7c9b6-q7wzt","liveness":"BROKEN","readiness":"ACCEPTING_TRAFFIC",...}
NAME                                 READY   STATUS    RESTARTS      AGE
hello-microservice-5f8d7c9b6-q7wzt   1/1     Running   1 (8s ago)    1m
</pre>

Note
<pre>
Same pod name, RESTARTS 1: liveness restarts the container, it does not replace the pod
</pre>

#### 2. Readiness Probe
Readiness answers "may this pod get traffic?". If it fails, the pod leaves the Service. Nothing restarts
```
oc set probe deploy/hello-microservice --readiness \
    --get-url=http://:8081/actuator/health/readiness --period-seconds=5 --failure-threshold=2
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/readiness/off; echo
sleep 15
oc get pods -l deployment=hello-microservice
oc get endpointslice -l kubernetes.io/service-name=hello-microservice -o json \
    | jq -c '[.items[].endpoints[] | {ip: .addresses[0], ready: .conditions.ready}]'
```

Turn it back on
```
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/readiness/on; echo
sleep 15
oc get pods -l deployment=hello-microservice
```

Expected output
<pre>
NAME                                 READY   STATUS    RESTARTS   AGE
hello-microservice-6b7f9d8c5-m4k2s   0/1     Running   0          1m
[{"ip":"10.128.2.41","ready":false}]
...
NAME                                 READY   STATUS    RESTARTS   AGE
hello-microservice-6b7f9d8c5-m4k2s   1/1     Running   0          1m
</pre>

#### 3. Startup Probe
A slow app needs time to start, but liveness should stay quick afterwards. A startup probe holds back the other probes until it passes once.
Add it first (up to 10 x 12 = 120 seconds), then make the app take 60 seconds to start
```
oc set probe deploy/hello-microservice --liveness --initial-delay-seconds=0
oc set probe deploy/hello-microservice --startup \
    --get-url=http://:8081/actuator/health/liveness --period-seconds=10 --failure-threshold=12
oc set env deploy/hello-microservice HELLO_STARTUP_DELAY=60s
oc rollout status deploy/hello-microservice --timeout=5m
oc get pods -l deployment=hello-microservice
```

Remove the delay, keep the startup probe
```
oc set env deploy/hello-microservice HELLO_STARTUP_DELAY-
oc rollout status deploy/hello-microservice
```

Expected output
<pre>
Waiting for deployment "hello-microservice" rollout to finish: 1 old replicas are pending termination...
deployment "hello-microservice" successfully rolled out
NAME                                 READY   STATUS    RESTARTS   AGE
hello-microservice-8c5d7f6b9-t9wq2   1/1     Running   0          75s
</pre>

Note
<pre>
- RESTARTS 0. Without the startup probe, liveness would kill the pod after 15 seconds, again and again
- liveness no longer needs --initial-delay-seconds: the startup probe does that job
</pre>

#### 4. HTTP, TCP and Exec Probes
A probe can call a URL (HTTP), open a port (TCP) or run a command in the container (exec). Make startup TCP and readiness exec
```
oc set probe deploy/hello-microservice --startup --open-tcp=8080 \
    --period-seconds=10 --failure-threshold=12
oc set probe deploy/hello-microservice --readiness --period-seconds=5 --failure-threshold=2 \
    -- curl -sf localhost:8081/actuator/health/readiness
oc rollout status deploy/hello-microservice
oc get deploy hello-microservice -o json | jq -c '.spec.template.spec.containers[0]
    | {startup: .startupProbe.tcpSocket, readiness: .readinessProbe.exec.command,
       liveness: .livenessProbe.httpGet.path}'
```

Expected output
<pre>
deployment "hello-microservice" successfully rolled out
{"startup":{"port":8080},"readiness":["curl","-sf","localhost:8081/actuator/health/readiness"],"liveness":"/actuator/health/liveness"}
</pre>

Note
<pre>
- HTTP : best for Spring Boot. The app says itself whether it is healthy
- TCP  : only checks that the port is open. Good for startup, weak for liveness
- exec : runs a command every period. Costs CPU, use it when there is no HTTP endpoint
</pre>

#### 5. Spring Boot Actuator Health Groups
A health group picks which checks count. Readiness includes the fake dependency "downstream", liveness does not
```
grep -A7 '      group:' ~/spring-ms/src/main/resources/application.yaml
```

Take the dependency down: readiness goes DOWN, liveness stays UP
```
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/downstream/down; echo
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/health/readiness \
    | jq -c '{status, downstream: .components.downstream.status}'
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/health/liveness \
    | jq -c '{status}'
sleep 15
oc get pods -l deployment=hello-microservice
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/downstream/up; echo
```

Expected output
<pre>
      group:
        readiness:
          include: readinessState,downstream
        liveness:
          include: livenessState
        dependencies:
          include: downstream,diskSpace
          show-details: always
...
{"status":"DOWN","downstream":"DOWN"}
{"status":"UP"}
NAME                                 READY   STATUS    RESTARTS   AGE
hello-microservice-7b8c9d6f5-h3n8v   0/1     Running   0          2m
</pre>

Note
<pre>
Never put a dependency in liveness: a database outage would restart every pod and fix nothing
</pre>

#### 6. Graceful Shutdown
server.shutdown: graceful lets running requests finish after SIGTERM (up to 20 seconds here).
Start a 10-second request, delete the pod 2 seconds later, and watch the request still finish
```
POD=$(oc get pods -l deployment=hello-microservice -o name)
oc exec $POD -- curl -s "localhost:8080/slow?seconds=10" &
sleep 2
oc delete $POD --wait=false
wait
oc get pods -l deployment=hello-microservice
```

Expected output
<pre>
pod "hello-microservice-7b8c9d6f5-h3n8v" deleted
Finished 10 s request on hello-microservice-7b8c9d6f5-h3n8v, started 2026-12-10T10:15:02Z
NAME                                 READY   STATUS    RESTARTS   AGE
hello-microservice-7b8c9d6f5-p6t2r   1/1     Running   0          40s
</pre>

Note
<pre>
- On SIGTERM Spring Boot sets readiness to OUT_OF_SERVICE, stops taking new requests and finishes the open ones
- Keep spring.lifecycle.timeout-per-shutdown-phase (20s) below terminationGracePeriodSeconds (30s)
- The new pod was started by the Deployment as soon as the old one began terminating
</pre>

#### 7. Adding Health Checks from the Web Console
Remove every probe, so the console starts from nothing
```
oc set probe deploy/hello-microservice --remove --liveness --readiness --startup
oc rollout status deploy/hello-microservice
```

In the web console https://console-openshift-console.apps.ocp4.palmeto.org
<pre>
1. Select project jegan
2. Workloads > Deployments > hello-microservice > Actions > Add Health Checks
3. Click Add Readiness probe and fill in:
     Type     HTTP GET
     Path     /actuator/health/readiness
     Port     8081
     Period   5
4. Click the check mark under the form, then Add
</pre>

Check what the console wrote
```
oc rollout status deploy/hello-microservice
oc get deploy hello-microservice -o json \
    | jq -c '.spec.template.spec.containers[0].readinessProbe'
```

Expected output
<pre>
deployment "hello-microservice" successfully rolled out
{"httpGet":{"path":"/actuator/health/readiness","port":8081,"scheme":"HTTP"},"timeoutSeconds":1,"periodSeconds":5,"successThreshold":1,"failureThreshold":3}
</pre>

Note
<pre>
The console writes the same probe as oc set probe. Topology also offers "Add health checks" when you click the node
</pre>

#### Clean up
```
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

## Lab - Volumes

Note
<pre>
- Replace jegan with your Linux user everywhere
- Lab files: ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code
- Steps 1 to 8 add volumes to hello-microservice. Steps 9 and 10 use StatefulSets from the openshift/ folder
- ADMIN parts need cluster-admin. Trainees skip them
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the app from the Probes lab: /config and /secret)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

```
oc login -u kubeadmin -p M5wF7-CwiWW-Xuofx-eWA5p --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc rollout status deploy/hello-microservice
```

Check that the cluster has a default StorageClass. Steps 5, 9 and 10 need it
```
oc get storageclass
```

Expected output
<pre>
...
Push successful
...
deployment "hello-microservice" successfully rolled out
NAME                     PROVISIONER                    RECLAIMPOLICY   VOLUMEBINDINGMODE      ...
lvms-vg1 (default)       topolvm.io                     Delete          WaitForFirstConsumer   ...
</pre>

Note
<pre>
- Your names differ. What matters is that one line says (default)
- No (default)? ADMIN marks one, using a NAME from the list:
  oc patch storageclass NAME -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
</pre>

#### 1. Volume Types
A volume is a directory a pod can mount. Its type says where the data comes from. List the types this cluster knows
```
oc explain pod.spec.volumes | grep -E '^  [a-zA-Z]+[[:space:]]+<'
```

Expected output
<pre>
  awsElasticBlockStore  <AWSElasticBlockStoreVolumeSource>
  ...
  configMap     <ConfigMapVolumeSource>
  csi   <CSIVolumeSource>
  downwardAPI   <DownwardAPIVolumeSource>
  emptyDir      <EmptyDirVolumeSource>
  ...
  persistentVolumeClaim <PersistentVolumeClaimVolumeSource>
  projected     <ProjectedVolumeSource>
  secret        <SecretVolumeSource>
  ...
</pre>

Note
<pre>
The ones you use day to day:
- emptyDir               scratch space, deleted with the pod                  (Step 2)
- configMap, secret      configuration files and credentials                  (Step 3)
- persistentVolumeClaim  storage that outlives the pod                        (Steps 4 to 10)
- hostPath               a node's own disk: blocked for normal users on OpenShift
</pre>

#### 2. emptyDir
Add an empty scratch directory, write a file, delete the pod
```
oc set volume deploy/hello-microservice --add --name=scratch --type=emptyDir --mount-path=/scratch
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- sh -c 'date > /scratch/hello.txt'
oc exec deploy/hello-microservice -- cat /scratch/hello.txt
oc delete pod -l deployment=hello-microservice --wait
oc wait --for=condition=Ready pod -l deployment=hello-microservice --timeout=120s
oc exec deploy/hello-microservice -- cat /scratch/hello.txt
```

Expected output
<pre>
deployment.apps/hello-microservice volume updated
deployment "hello-microservice" successfully rolled out
Thu Dec 10 10:12:03 UTC 2026
pod "hello-microservice-6d8f7c9b5-k2xq7" deleted
pod/hello-microservice-6d8f7c9b5-z8mwd condition met
cat: /scratch/hello.txt: No such file or directory
command terminated with exit code 1
</pre>

Note
<pre>
emptyDir lives as long as the pod. It survives a container restart, not a new pod
</pre>

#### 3. ConfigMap and Secret Volumes
Each key becomes a file. Spring Boot reads an application.yaml from /config, and db.password from /etc/secrets/db/password
```
printf 'hello:\n  message: Hello from a ConfigMap volume\n' > /tmp/application.yaml
oc create configmap hello-config --from-file=/tmp/application.yaml
oc create secret generic hello-db \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1

oc set volume deploy/hello-microservice --add --type=configmap --configmap-name=hello-config \
    --mount-path=/config
oc set volume deploy/hello-microservice --add --type=secret --secret-name=hello-db \
    --mount-path=/etc/secrets/db
oc set env deploy/hello-microservice SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/config/
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- ls /config /etc/secrets/db
oc exec deploy/hello-microservice -- curl -s localhost:8080/config | jq -c '{message}'
oc exec deploy/hello-microservice -- curl -s localhost:8080/secret | jq -c .
```

Expected output
<pre>
configmap/hello-config created
secret/hello-db created
...
deployment "hello-microservice" successfully rolled out
/config:
application.yaml

/etc/secrets/db:
password
username
{"message":"Hello from a ConfigMap volume"}
{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"Config tree '/etc/secrets'"}
</pre>

Note
<pre>
- passwordFingerprint is the start of the password's SHA-256. The app never shows the password
- Mounted files follow the ConfigMap or Secret: the kubelet updates them within about a minute
</pre>

#### 4. Persistent Volume (PV)
A PV is a piece of real storage: a disk, an NFS share, a Ceph volume. PVs belong to the cluster, not to a project, so trainees cannot list them
```
oc auth can-i list persistentvolumes
```

ADMIN - the trainer shows the PVs of the cluster
```
oc get pv -o custom-columns=NAME:.metadata.name,SIZE:.spec.capacity.storage,\
MODES:.spec.accessModes,RECLAIM:.spec.persistentVolumeReclaimPolicy,\
STATUS:.status.phase,CLAIM:.spec.claimRef.name,CLASS:.spec.storageClassName
```

Expected output
<pre>
no
NAME                                       SIZE   MODES             RECLAIM   STATUS   CLAIM            CLASS
pvc-3f6c2a1e-8d4b-4f1a-9c2e-5b7d0e9a1c44   10Gi   [ReadWriteOnce]   Delete    Bound    prometheus-k8s   lvms-vg1
</pre>

Note
<pre>
- RECLAIM Delete: the storage is wiped when its claim is deleted. Retain keeps it for an admin
- You never create a PV in this lab: a StorageClass makes one for each claim (Step 6)
</pre>

#### 5. Persistent Volume Claim (PVC)
A PVC asks for storage: "1 GiB, one node at a time". oc set volume creates the claim and mounts it.
Recreate stops the old pod before the new one starts, because only one node can attach this disk at a time
```
oc patch deploy/hello-microservice \
    -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
oc set volume deploy/hello-microservice --add --name=data --type=pvc --claim-name=hello-data \
    --claim-size=1Gi --claim-mode=ReadWriteOnce --mount-path=/data
oc rollout status deploy/hello-microservice
oc get pvc hello-data
```

Write a file, delete the pod: the file is still there
```
oc exec deploy/hello-microservice -- sh -c 'date > /data/hello.txt'
oc delete pod -l deployment=hello-microservice --wait
oc wait --for=condition=Ready pod -l deployment=hello-microservice --timeout=180s
oc exec deploy/hello-microservice -- cat /data/hello.txt
```

Expected output
<pre>
deployment.apps/hello-microservice patched
deployment.apps/hello-microservice volume updated
deployment "hello-microservice" successfully rolled out
NAME         STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
hello-data   Bound    pvc-9b1e6c2d-4a7f-4e3b-8d5c-2f0a1b6e7c93   1Gi        RWO            lvms-vg1       30s
pod "hello-microservice-5c7d9f8b6-p4t2n" deleted
pod/hello-microservice-5c7d9f8b6-w9h3k condition met
Thu Dec 10 10:20:41 UTC 2026
</pre>

#### 6. StorageClass and Dynamic Provisioning
You asked for a claim, not a disk. The StorageClass's provisioner made the PV for it
```
oc get pvc hello-data -o jsonpath='{.spec.storageClassName} {.spec.volumeName}{"\n"}'
oc get storageclass $(oc get pvc hello-data -o jsonpath='{.spec.storageClassName}') \
    -o jsonpath='{.provisioner} {.reclaimPolicy} {.volumeBindingMode}{"\n"}'
oc get events --field-selector involvedObject.name=hello-data \
    -o custom-columns=REASON:.reason,MESSAGE:.message
```

Expected output
<pre>
lvms-vg1 pvc-9b1e6c2d-4a7f-4e3b-8d5c-2f0a1b6e7c93
topolvm.io Delete WaitForFirstConsumer
REASON                  MESSAGE
WaitForFirstConsumer    waiting for first consumer to be created before binding
Provisioning            External provisioner is provisioning volume for claim "jegan/hello-data"
ProvisioningSucceeded   Successfully provisioned volume pvc-9b1e6c2d-4a7f-4e3b-8d5c-2f0a1b6e7c93
</pre>

Note
<pre>
- WaitForFirstConsumer: the disk is made only when a pod needs it, on that pod's node
- Immediate: the disk is made as soon as the claim exists
- Events last about an hour. If the list is empty, that part has expired
</pre>

#### 7. Access Modes
The claim is ReadWriteOnce (RWO): one node at a time. Ask for a second pod and see where it runs
```
oc get pvc hello-data -o jsonpath='{.status.accessModes}{"\n"}'
oc scale deploy/hello-microservice --replicas=2
sleep 60
oc get pods -l deployment=hello-microservice -o wide
oc get events --field-selector reason=FailedAttachVolume -o custom-columns=MESSAGE:.message
oc scale deploy/hello-microservice --replicas=1
```

Expected output
<pre>
["ReadWriteOnce"]
deployment.apps/hello-microservice scaled
NAME                                 READY   STATUS              ...   NODE
hello-microservice-5c7d9f8b6-w9h3k   1/1     Running             ...   worker-1
hello-microservice-5c7d9f8b6-x7k4r   0/1     ContainerCreating   ...   worker-2
MESSAGE
Multi-Attach error for volume "pvc-9b1e6c2d-..." Volume is already used by pod(s) hello-microservice-5c7d9f8b6-w9h3k
deployment.apps/hello-microservice scaled
</pre>

Note
<pre>
- If both pods landed on the same node, both run: RWO means one node, not one pod
- With topolvm (LVM Storage) the second pod is held to the first pod's node instead
- ReadWriteOnce (RWO)      one node reads and writes. Databases
- ReadWriteOncePod (RWOP)  exactly one pod
- ReadOnlyMany (ROX)       many nodes read
- ReadWriteMany (RWX)      many nodes read and write. Needs file storage such as NFS or CephFS
</pre>

#### 8. Volume Mounts
A volume is defined once in the pod. A volume mount puts it at a path in one container. List them
```
oc set volume deploy/hello-microservice
```

Two mount options: readOnly, and subPath to mount a single file. ConfigMap and Secret volumes are always read-only
```
oc exec deploy/hello-microservice -- touch /config/test
oc exec deploy/hello-microservice -- touch /data/test
oc set volume deploy/hello-microservice --add --name=one-file --type=configmap \
    --configmap-name=hello-config --sub-path=application.yaml --mount-path=/opt/app/application.yaml
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- ls -l /opt/app
```

Expected output
<pre>
 deployments/hello-microservice
  configMap/hello-config as volume-...
    mounted at /config
  secret/hello-db as volume-...
    mounted at /etc/secrets/db
  empty directory as scratch
    mounted at /scratch
  pvc/hello-data (allocated 1GiB) as data
    mounted at /data
touch: cannot touch '/config/test': Read-only file system
command terminated with exit code 1
...
deployment "hello-microservice" successfully rolled out
total 4
-rw-r--r--. 1 root 1000720000 46 Dec 10 10:30 application.yaml
</pre>

Note
<pre>
- touch /data/test worked: the PVC is read-write
- A subPath file is copied once. Unlike /config, it does not change when the ConfigMap changes
</pre>

#### 9. StatefulSet Overview
A StatefulSet gives each pod a fixed name and its own PVC. Apply one with two pods
```
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/openshift
oc apply -f hello-statefulset.yaml
oc rollout status statefulset/web
oc get pods,pvc -l app=web
```

Each pod writes its name to its own disk. Delete web-0: it comes back with the same name and the same disk
```
oc exec web-0 -- sh -c 'hostname > /data/who.txt'
oc exec web-1 -- sh -c 'hostname > /data/who.txt'
oc delete pod web-0 --wait
oc wait --for=condition=Ready pod/web-0 --timeout=180s
oc exec web-0 -- cat /data/who.txt
oc exec web-1 -- cat /data/who.txt
```

Expected output
<pre>
service/web created
statefulset.apps/web created
partitioned roll out complete: 2 new pods have been updated...
NAME        READY   STATUS    RESTARTS   AGE
pod/web-0   1/1     Running   0          40s
pod/web-1   1/1     Running   0          25s
NAME                               STATUS   VOLUME      CAPACITY   ACCESS MODES   ...
persistentvolumeclaim/data-web-0   Bound    pvc-1a2b... 1Gi        RWO            ...
persistentvolumeclaim/data-web-1   Bound    pvc-3c4d... 1Gi        RWO            ...
...
web-0
web-1
</pre>

Note
<pre>
- Deployment: random pod names, one shared claim. StatefulSet: web-0, web-1, one claim each
- Pods start in order, web-0 first. Each has a DNS name: web-0.web.jegan.svc
</pre>

#### 10. Deploying PostgreSQL with Persistent Volume
The image reads its user, password and database from the Secret postgresql. Create the Secret first, then the StatefulSet
```
oc create secret generic postgresql --from-literal=POSTGRESQL_USER=hello \
    --from-literal=POSTGRESQL_PASSWORD=Passw0rd-v1 --from-literal=POSTGRESQL_DATABASE=hello
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/openshift
oc apply -f postgresql.yaml
oc rollout status statefulset/postgresql --timeout=5m
oc get pvc data-postgresql-0
```

Add a row, delete the pod, read the row back
```
oc exec postgresql-0 -- psql -d hello -c "CREATE TABLE notes (text varchar(80));"
oc exec postgresql-0 -- psql -d hello -c "INSERT INTO notes VALUES ('saved before the delete');"
oc delete pod postgresql-0 --wait
oc wait --for=condition=Ready pod/postgresql-0 --timeout=180s
oc exec postgresql-0 -- psql -d hello -c "SELECT * FROM notes;"
```

Expected output
<pre>
secret/postgresql created
service/postgresql created
statefulset.apps/postgresql created
partitioned roll out complete: 1 new pods have been updated...
NAME                STATUS   VOLUME          CAPACITY   ACCESS MODES   STORAGECLASS   AGE
data-postgresql-0   Bound    pvc-5e6f...     1Gi        RWO            lvms-vg1       50s
CREATE TABLE
INSERT 0 1
pod "postgresql-0" deleted
pod/postgresql-0 condition met
          text
-------------------------
 saved before the delete
(1 row)
</pre>

Note
<pre>
- The data lives in the PVC data-postgresql-0 at /var/lib/pgsql/data, not in the pod
- oc delete statefulset postgresql keeps the PVC. Delete it yourself when the data is no longer needed
</pre>

#### Clean up
Deleting the project deletes its PVCs. With reclaim policy Delete, the PVs and their data go too
```
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

## Lab - Volumes

Note
<pre>
- Replace jegan with your Linux user everywhere
- Lab files: ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code
- Steps 1 to 8 add volumes to hello-microservice. Steps 9 and 10 use StatefulSets from the openshift/ folder
- ADMIN parts need cluster-admin. Trainees skip them
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the app from the Probes lab: /config and /secret)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc rollout status deploy/hello-microservice
```

Check that the cluster has a default StorageClass. Steps 5, 9 and 10 need it
```
oc get storageclass
```

Expected output
<pre>
...
Push successful
...
deployment "hello-microservice" successfully rolled out
NAME                     PROVISIONER                    RECLAIMPOLICY   VOLUMEBINDINGMODE      ...
lvms-vg1 (default)       topolvm.io                     Delete          WaitForFirstConsumer   ...
</pre>

Note
<pre>
Your names differ. What matters is that one line says (default)
</pre>

ADMIN - only if no line says (default): mark one, replacing NAME with a name from the list
```
oc patch storageclass NAME \
    -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
```

#### 1. Volume Types
A volume is a directory a pod can mount. Its type says where the data comes from. List the types this cluster knows
```
oc explain pod.spec.volumes | grep -E '^  [a-zA-Z]+[[:space:]]+<'
```

Expected output
<pre>
  awsElasticBlockStore  <AWSElasticBlockStoreVolumeSource>
  ...
  configMap     <ConfigMapVolumeSource>
  csi   <CSIVolumeSource>
  downwardAPI   <DownwardAPIVolumeSource>
  emptyDir      <EmptyDirVolumeSource>
  ...
  persistentVolumeClaim <PersistentVolumeClaimVolumeSource>
  projected     <ProjectedVolumeSource>
  secret        <SecretVolumeSource>
  ...
</pre>

Note
<pre>
The ones you use day to day:
- emptyDir               scratch space, deleted with the pod                  (Step 2)
- configMap, secret      configuration files and credentials                  (Step 3)
- persistentVolumeClaim  storage that outlives the pod                        (Steps 4 to 10)
- hostPath               a node's own disk: blocked for normal users on OpenShift
</pre>

#### 2. emptyDir
Add an empty scratch directory, write a file, delete the pod
```
oc set volume deploy/hello-microservice --add --name=scratch --type=emptyDir --mount-path=/scratch
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- sh -c 'date > /scratch/hello.txt'
oc exec deploy/hello-microservice -- cat /scratch/hello.txt
oc delete pod -l deployment=hello-microservice --wait
oc wait --for=condition=Ready pod -l deployment=hello-microservice --timeout=120s
oc exec deploy/hello-microservice -- cat /scratch/hello.txt
```

Expected output
<pre>
deployment.apps/hello-microservice volume updated
deployment "hello-microservice" successfully rolled out
Thu Dec 10 10:12:03 UTC 2026
pod "hello-microservice-6d8f7c9b5-k2xq7" deleted
pod/hello-microservice-6d8f7c9b5-z8mwd condition met
cat: /scratch/hello.txt: No such file or directory
command terminated with exit code 1
</pre>

Note
<pre>
emptyDir lives as long as the pod. It survives a container restart, not a new pod
</pre>

#### 3. ConfigMap and Secret Volumes
Each key becomes a file. Spring Boot reads an application.yaml from /config, and db.password from /etc/secrets/db/password
```
printf 'hello:\n  message: Hello from a ConfigMap volume\n' > /tmp/application.yaml
oc create configmap hello-config --from-file=/tmp/application.yaml
oc create secret generic hello-db \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1

oc set volume deploy/hello-microservice --add --type=configmap --configmap-name=hello-config \
    --mount-path=/config
oc set volume deploy/hello-microservice --add --type=secret --secret-name=hello-db \
    --mount-path=/etc/secrets/db
oc set env deploy/hello-microservice SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/config/
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- ls /config /etc/secrets/db
oc exec deploy/hello-microservice -- curl -s localhost:8080/config | jq -c '{message}'
oc exec deploy/hello-microservice -- curl -s localhost:8080/secret | jq -c .
```

Expected output
<pre>
configmap/hello-config created
secret/hello-db created
...
deployment "hello-microservice" successfully rolled out
/config:
application.yaml

/etc/secrets/db:
password
username
{"message":"Hello from a ConfigMap volume"}
{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"Config tree '/etc/secrets'"}
</pre>

Note
<pre>
- passwordFingerprint is the start of the password's SHA-256. The app never shows the password
- Mounted files follow the ConfigMap or Secret: the kubelet updates them within about a minute
</pre>

#### 4. Persistent Volume (PV)
A PV is a piece of real storage: a disk, an NFS share, a Ceph volume. PVs belong to the cluster, not to a project, so trainees cannot list them
```
oc auth can-i list persistentvolumes
```

ADMIN - the trainer shows the PVs of the cluster
```
oc get pv -o custom-columns=NAME:.metadata.name,SIZE:.spec.capacity.storage,\
MODES:.spec.accessModes,RECLAIM:.spec.persistentVolumeReclaimPolicy,\
STATUS:.status.phase,CLAIM:.spec.claimRef.name,CLASS:.spec.storageClassName
```

Expected output
<pre>
no
NAME                                       SIZE   MODES             RECLAIM   STATUS   CLAIM            CLASS
pvc-3f6c2a1e-8d4b-4f1a-9c2e-5b7d0e9a1c44   10Gi   [ReadWriteOnce]   Delete    Bound    prometheus-k8s   lvms-vg1
</pre>

Note
<pre>
- RECLAIM Delete: the storage is wiped when its claim is deleted. Retain keeps it for an admin
- You never create a PV in this lab: a StorageClass makes one for each claim (Step 6)
</pre>

#### 5. Persistent Volume Claim (PVC)
A PVC asks for storage: "1 GiB, one node at a time". oc set volume creates the claim and mounts it.
Recreate stops the old pod before the new one starts, because only one node can attach this disk at a time
```
oc patch deploy/hello-microservice \
    -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
oc set volume deploy/hello-microservice --add --name=data --type=pvc --claim-name=hello-data \
    --claim-size=1Gi --claim-mode=ReadWriteOnce --mount-path=/data
oc rollout status deploy/hello-microservice
oc get pvc hello-data
```

Write a file, delete the pod: the file is still there
```
oc exec deploy/hello-microservice -- sh -c 'date > /data/hello.txt'
oc delete pod -l deployment=hello-microservice --wait
oc wait --for=condition=Ready pod -l deployment=hello-microservice --timeout=180s
oc exec deploy/hello-microservice -- cat /data/hello.txt
```

Expected output
<pre>
deployment.apps/hello-microservice patched
deployment.apps/hello-microservice volume updated
deployment "hello-microservice" successfully rolled out
NAME         STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
hello-data   Bound    pvc-9b1e6c2d-4a7f-4e3b-8d5c-2f0a1b6e7c93   1Gi        RWO            lvms-vg1       30s
pod "hello-microservice-5c7d9f8b6-p4t2n" deleted
pod/hello-microservice-5c7d9f8b6-w9h3k condition met
Thu Dec 10 10:20:41 UTC 2026
</pre>

#### 6. StorageClass and Dynamic Provisioning
You asked for a claim, not a disk. The StorageClass's provisioner made the PV for it
```
oc get pvc hello-data -o jsonpath='{.spec.storageClassName} {.spec.volumeName}{"\n"}'
oc get storageclass $(oc get pvc hello-data -o jsonpath='{.spec.storageClassName}') \
    -o jsonpath='{.provisioner} {.reclaimPolicy} {.volumeBindingMode}{"\n"}'
oc get events --field-selector involvedObject.name=hello-data \
    -o custom-columns=REASON:.reason,MESSAGE:.message
```

Expected output
<pre>
lvms-vg1 pvc-9b1e6c2d-4a7f-4e3b-8d5c-2f0a1b6e7c93
topolvm.io Delete WaitForFirstConsumer
REASON                  MESSAGE
WaitForFirstConsumer    waiting for first consumer to be created before binding
Provisioning            External provisioner is provisioning volume for claim "jegan/hello-data"
ProvisioningSucceeded   Successfully provisioned volume pvc-9b1e6c2d-4a7f-4e3b-8d5c-2f0a1b6e7c93
</pre>

Note
<pre>
- WaitForFirstConsumer: the disk is made only when a pod needs it, on that pod's node
- Immediate: the disk is made as soon as the claim exists
- Events last about an hour. If the list is empty, that part has expired
</pre>

#### 7. Access Modes
The claim is ReadWriteOnce (RWO): one node at a time. Ask for a second pod and see where it runs
```
oc get pvc hello-data -o jsonpath='{.status.accessModes}{"\n"}'
oc scale deploy/hello-microservice --replicas=2
sleep 60
oc get pods -l deployment=hello-microservice -o wide
oc get events --field-selector reason=FailedAttachVolume -o custom-columns=MESSAGE:.message
oc scale deploy/hello-microservice --replicas=1
```

Expected output
<pre>
["ReadWriteOnce"]
deployment.apps/hello-microservice scaled
NAME                                 READY   STATUS              ...   NODE
hello-microservice-5c7d9f8b6-w9h3k   1/1     Running             ...   worker-1
hello-microservice-5c7d9f8b6-x7k4r   0/1     ContainerCreating   ...   worker-2
MESSAGE
Multi-Attach error for volume "pvc-9b1e6c2d-..." Volume is already used by pod(s) hello-microservice-5c7d9f8b6-w9h3k
deployment.apps/hello-microservice scaled
</pre>

Note
<pre>
- If both pods landed on the same node, both run: RWO means one node, not one pod
- With topolvm (LVM Storage) the second pod is held to the first pod's node instead
- ReadWriteOnce (RWO)      one node reads and writes. Databases
- ReadWriteOncePod (RWOP)  exactly one pod
- ReadOnlyMany (ROX)       many nodes read
- ReadWriteMany (RWX)      many nodes read and write. Needs file storage such as NFS or CephFS
</pre>

#### 8. Volume Mounts
A volume is defined once in the pod. A volume mount puts it at a path in one container. List them
```
oc set volume deploy/hello-microservice
```

Two mount options: readOnly, and subPath to mount a single file. ConfigMap and Secret volumes are always read-only
```
oc exec deploy/hello-microservice -- touch /config/test
oc exec deploy/hello-microservice -- touch /data/test
oc set volume deploy/hello-microservice --add --name=one-file --type=configmap \
    --configmap-name=hello-config --sub-path=application.yaml --mount-path=/opt/app/application.yaml
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- ls -l /opt/app
```

Expected output
<pre>
 deployments/hello-microservice
  configMap/hello-config as volume-...
    mounted at /config
  secret/hello-db as volume-...
    mounted at /etc/secrets/db
  empty directory as scratch
    mounted at /scratch
  pvc/hello-data (allocated 1GiB) as data
    mounted at /data
touch: cannot touch '/config/test': Read-only file system
command terminated with exit code 1
...
deployment "hello-microservice" successfully rolled out
total 4
-rw-r--r--. 1 root 1000720000 46 Dec 10 10:30 application.yaml
</pre>

Note
<pre>
- touch /data/test worked: the PVC is read-write
- A subPath file is copied once. Unlike /config, it does not change when the ConfigMap changes
</pre>

#### 9. StatefulSet Overview
A StatefulSet gives each pod a fixed name and its own PVC. Apply one with two pods
```
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/openshift
oc apply -f hello-statefulset.yaml
oc rollout status statefulset/web
oc get pods,pvc -l app=web
```

Each pod writes its name to its own disk. Delete web-0: it comes back with the same name and the same disk
```
oc exec web-0 -- sh -c 'hostname > /data/who.txt'
oc exec web-1 -- sh -c 'hostname > /data/who.txt'
oc delete pod web-0 --wait
oc wait --for=condition=Ready pod/web-0 --timeout=180s
oc exec web-0 -- cat /data/who.txt
oc exec web-1 -- cat /data/who.txt
```

Expected output
<pre>
service/web created
statefulset.apps/web created
partitioned roll out complete: 2 new pods have been updated...
NAME        READY   STATUS    RESTARTS   AGE
pod/web-0   1/1     Running   0          40s
pod/web-1   1/1     Running   0          25s
NAME                               STATUS   VOLUME      CAPACITY   ACCESS MODES   ...
persistentvolumeclaim/data-web-0   Bound    pvc-1a2b... 1Gi        RWO            ...
persistentvolumeclaim/data-web-1   Bound    pvc-3c4d... 1Gi        RWO            ...
...
web-0
web-1
</pre>

Note
<pre>
- Deployment: random pod names, one shared claim. StatefulSet: web-0, web-1, one claim each
- Pods start in order, web-0 first. Each has a DNS name: web-0.web.jegan.svc
</pre>

#### 10. Deploying PostgreSQL with Persistent Volume
The image reads its user, password and database from the Secret postgresql. Create the Secret first, then the StatefulSet
```
oc create secret generic postgresql --from-literal=POSTGRESQL_USER=hello \
    --from-literal=POSTGRESQL_PASSWORD=Passw0rd-v1 --from-literal=POSTGRESQL_DATABASE=hello
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/openshift
oc apply -f postgresql.yaml
oc rollout status statefulset/postgresql --timeout=5m
oc get pvc data-postgresql-0
```

Add a row, delete the pod, read the row back
```
oc exec postgresql-0 -- psql -d hello -c "CREATE TABLE notes (text varchar(80));"
oc exec postgresql-0 -- psql -d hello -c "INSERT INTO notes VALUES ('saved before the delete');"
oc delete pod postgresql-0 --wait
oc wait --for=condition=Ready pod/postgresql-0 --timeout=180s
oc exec postgresql-0 -- psql -d hello -c "SELECT * FROM notes;"
```

Expected output
<pre>
secret/postgresql created
service/postgresql created
statefulset.apps/postgresql created
partitioned roll out complete: 1 new pods have been updated...
NAME                STATUS   VOLUME          CAPACITY   ACCESS MODES   STORAGECLASS   AGE
data-postgresql-0   Bound    pvc-5e6f...     1Gi        RWO            lvms-vg1       50s
CREATE TABLE
INSERT 0 1
pod "postgresql-0" deleted
pod/postgresql-0 condition met
          text
-------------------------
 saved before the delete
(1 row)
</pre>

Note
<pre>
- The data lives in the PVC data-postgresql-0 at /var/lib/pgsql/data, not in the pod
- oc delete statefulset postgresql keeps the PVC. Delete it yourself when the data is no longer needed
</pre>

#### Clean up
Deleting the project deletes its PVCs. With reclaim policy Delete, the PVs and their data go too
```
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

## Lab - Sidecar Containers

Note
<pre>
- Replace jegan with your Linux user everywhere
- Lab files: ~/openshift-dec-2026/Day4/Sidecar-Containers-hello-microservice-code
- No ADMIN setup: everything runs in your own project
- Native sidecars (Step 3) need Kubernetes 1.29 or later (OpenShift 4.16 or later)
- The app is the one from the Volumes lab, unchanged. YAML files are in openshift/,
  SQL files in migrations/
</pre>

## Lab steps

#### Prepare - build and deploy the app
Fresh clone, then copy in the solution (the app from the Volumes lab)
```
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Sidecar-Containers-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/
```

```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc rollout status deploy/hello-microservice
```

Check the cluster version. Step 3 needs Kubernetes 1.29 or later
```
oc version
```

Expected output
<pre>
...
Push successful
...
deployment "hello-microservice" successfully rolled out
Client Version: 4.x.y
Kubernetes Version: v1.36.6
...
</pre>

#### 1. Multi-container Pod Patterns
A pod can run more than one container. They share the pod's network (localhost) and can share volumes.
Run the app and a client container in one pod. The client calls the app on localhost:8080
```
oc set image-lookup hello-microservice
cd ~/openshift-dec-2026/Day4/Sidecar-Containers-hello-microservice-code
oc apply -f openshift/two-containers-pod.yaml
oc wait --for=condition=Ready pod/two-containers --timeout=120s
oc get pod two-containers
sleep 15
oc logs two-containers -c client --tail=2
oc exec two-containers -c app -- cat /etc/hostname
oc exec two-containers -c client -- cat /etc/hostname
oc delete pod two-containers
```

Expected output
<pre>
imagestream.image.openshift.io/hello-microservice image lookup updated
pod/two-containers created
pod/two-containers condition met
NAME             READY   STATUS    RESTARTS   AGE
two-containers   2/2     Running   0          12s
10:20:25 Hello Microservice 1.0 !
10:20:30 Hello Microservice 1.0 !
two-containers
two-containers
pod "two-containers" deleted
</pre>

Note
<pre>
- READY 2/2: two containers, one pod, one IP address, one hostname
- oc set image-lookup lets a plain Pod use the image stream name hello-microservice:latest
- The common patterns:
  Sidecar          adds a feature next to the app     log shipper, Vault Agent (Secrets lab)
  Ambassador       proxies the app's outbound calls   local proxy to a remote API
  Adapter          converts the app's output          legacy log lines to JSON
  Init container   runs once, before the app          wait for a database, Flyway (Steps 4, 5)
</pre>

#### 2. Sidecar Containers
A classic sidecar is a second entry under containers. Turn on the Tomcat access log in /logs, a shared emptyDir,
and add a sidecar access-log that prints the file
```
oc set env deploy/hello-microservice SERVER_TOMCAT_ACCESSLOG_ENABLED=true \
    SERVER_TOMCAT_ACCESSLOG_DIRECTORY=/logs SERVER_TOMCAT_ACCESSLOG_ROTATE=false \
    SERVER_TOMCAT_ACCESSLOG_BUFFERED=false
oc patch deploy/hello-microservice --patch-file=openshift/patch-classic-sidecar.yaml
oc rollout status deploy/hello-microservice
oc get pods -l deployment=hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/; echo
oc logs deploy/hello-microservice -c access-log --tail=1
```

Expected output
<pre>
deployment.apps/hello-microservice updated
deployment.apps/hello-microservice patched
deployment "hello-microservice" successfully rolled out
NAME                                  READY   STATUS    RESTARTS   AGE
hello-microservice-6c9b7d8f5-p4x2n    2/2     Running   0          20s
Hello Microservice 1.0 !
127.0.0.1 - - [10/Dec/2026:10:25:41 +0000] "GET / HTTP/1.1" 200 24
</pre>

Note
<pre>
- The app writes the file, the sidecar ships it. The app needs no logging code for this
- A classic sidecar has no start order: it may start before or after the app.
  tail -F waits until the file appears
- With two containers, oc exec and oc logs need -c to pick one
</pre>

#### 3. Native Sidecar Containers
A native sidecar is an init container with restartPolicy: Always.
It starts before the app, keeps running next to it, and stops after it.
Move access-log from containers to initContainers
```
oc patch deploy/hello-microservice --patch-file=openshift/patch-native-sidecar.yaml
oc rollout status deploy/hello-microservice
oc get deploy hello-microservice \
    -o jsonpath='{.spec.template.spec.initContainers[*].name}{"\n"}'
POD=$(oc get pods -l deployment=hello-microservice \
    --sort-by=.metadata.creationTimestamp -o name | tail -1)
oc get $POD -o json | jq -r '.status | (.initContainerStatuses[], .containerStatuses[])
    | "\(.name) started \(.state.running.startedAt)"'
oc get pods -l deployment=hello-microservice
```

Expected output
<pre>
deployment.apps/hello-microservice patched
deployment "hello-microservice" successfully rolled out
access-log
access-log started 2026-12-10T10:28:02Z
hello-microservice started 2026-12-10T10:28:03Z
NAME                                  READY   STATUS    RESTARTS   AGE
hello-microservice-7f6b8c4d9-k5m3q    2/2     Running   0          30s
</pre>

The difference shows best in a Job. Run the same Job twice: the main container works for 10 seconds,
the helper runs forever. One Job has a classic sidecar, the other a native one
```
oc apply -f openshift/job-classic-sidecar.yaml -f openshift/job-native-sidecar.yaml
sleep 45
oc get jobs
oc get pods -l job-name
oc delete job report-classic report-native
```

Expected output
<pre>
job.batch/report-classic created
job.batch/report-native created
NAME             STATUS     COMPLETIONS   DURATION   AGE
report-classic   Running    0/1           45s        45s
report-native    Complete   1/1           16s        45s
NAME                   READY   STATUS      RESTARTS   AGE
report-classic-x7k2p   1/2     NotReady    0          45s
report-native-q9w4m    0/2     Completed   0          45s
</pre>

Note
<pre>
- Classic: the helper never exits, so the pod and the Job never finish
- Native: Kubernetes stops the helper once the main container is done, and the Job completes
- The helper traps SIGTERM (trap 'exit 0' TERM) so it stops at once instead of after 30 seconds
- Native sidecars: beta and on by default in Kubernetes 1.29 (OpenShift 4.16), stable in 1.33.
  On an older cluster restartPolicy is rejected or ignored
- A "would violate PodSecurity" warning on apply is harmless: OpenShift adds the settings to the pod
</pre>

#### 4. Init Containers
An init container runs to completion before the app starts. Several run one after another, in order.
Add one that waits for PostgreSQL. There is no database yet, so the new pod waits
```
oc patch deploy/hello-microservice --patch-file=openshift/patch-init-wait.yaml
sleep 20
oc get pods -l deployment=hello-microservice
POD=$(oc get pods -l deployment=hello-microservice --field-selector=status.phase=Pending -o name)
oc logs $POD -c wait-for-postgresql --tail=2
```

Expected output
<pre>
deployment.apps/hello-microservice patched
NAME                                  READY   STATUS     RESTARTS   AGE
hello-microservice-5c8d9f7b6-r2t8w    0/2     Init:1/2   0          20s
hello-microservice-7f6b8c4d9-k5m3q    2/2     Running    0          3m
waiting for postgresql
waiting for postgresql
</pre>

Create the database. The image reads user, password and database name from the Secret hello-db
```
oc create secret generic hello-db --from-literal=POSTGRESQL_USER=hello \
    --from-literal=POSTGRESQL_PASSWORD=Passw0rd-v1 --from-literal=POSTGRESQL_DATABASE=hellodb
oc new-app quay.io/sclorg/postgresql-16-c9s --name=postgresql
oc set env deploy/postgresql --from=secret/hello-db
oc rollout status deploy/postgresql
oc rollout status deploy/hello-microservice
oc logs $POD -c wait-for-postgresql --tail=1
oc get pods
```

Expected output
<pre>
...
deployment "postgresql" successfully rolled out
deployment "hello-microservice" successfully rolled out
postgresql is up
NAME                                  READY   STATUS    RESTARTS   AGE
hello-microservice-5c8d9f7b6-r2t8w    2/2     Running   0          2m
postgresql-6d5f8b7c9-h8v4n            1/1     Running   0          40s
</pre>

Note
<pre>
- Init:1/2 = access-log (the native sidecar) is running, wait-for-postgresql is not done yet
- The old pod kept serving while the new one waited: a rolling update never removes
  a working pod for one that is not Ready
- A failing init container is restarted (Init:CrashLoopBackOff) and the app never starts
</pre>

#### 5. Running Database Migrations with Init Containers
Flyway runs the SQL files in migrations/ before the app starts. It records each version in the
table flyway_schema_history, so a migration runs once. Start with V1
```
oc create configmap hello-migrations --from-file=migrations/V1__create_greetings.sql
oc patch deploy/hello-microservice --patch-file=openshift/patch-init-flyway.yaml
oc rollout status deploy/hello-microservice --timeout=5m
oc logs deploy/hello-microservice -c flyway-migrate --tail=1
oc exec deploy/postgresql -- psql -d hellodb -c 'SELECT * FROM greetings;'
```

Expected output
<pre>
configmap/hello-migrations created
deployment.apps/hello-microservice patched
deployment "hello-microservice" successfully rolled out
Successfully applied 1 migration to schema "public", now at version v1 (execution time 00:00.031s)
 id |      message
----+-------------------
  1 | Hello from Flyway
(1 row)
</pre>

Add V2 and restart. Flyway applies only V2
```
oc set data configmap/hello-migrations --from-file=migrations/V2__add_language.sql
oc rollout restart deploy/hello-microservice
oc rollout status deploy/hello-microservice --timeout=5m
oc logs deploy/hello-microservice -c flyway-migrate --tail=1
oc exec deploy/postgresql -- psql -d hellodb -c 'SELECT * FROM greetings;'
oc exec deploy/postgresql -- psql -d hellodb \
    -c 'SELECT version, description, success FROM flyway_schema_history;'
```

Expected output
<pre>
configmap/hello-migrations data updated
deployment.apps/hello-microservice restarted
deployment "hello-microservice" successfully rolled out
Successfully applied 1 migration to schema "public", now at version v2 (execution time 00:00.024s)
 id |      message      | language
----+-------------------+----------
  1 | Hello from Flyway | en
  2 | Hola desde Flyway | es
(2 rows)
 version |   description    | success
---------+------------------+---------
 1       | create greetings | t
 2       | add language     | t
(2 rows)
</pre>

Restart once more: nothing to do
```
oc rollout restart deploy/hello-microservice
oc rollout status deploy/hello-microservice --timeout=5m
oc logs deploy/hello-microservice -c flyway-migrate --tail=1
```

Expected output
<pre>
Schema "public" is up to date. No migration necessary.
</pre>

Note
<pre>
- Order: access-log (native sidecar), wait-for-postgresql, flyway-migrate, then the app
- The schema is ready before the app starts, and before any replica gets traffic
- Never edit a migration that already ran. Add V3__...sql instead
- Two replicas starting at once is safe: Flyway locks the history table, the second one waits
- A failing migration leaves the new pod in Init:CrashLoopBackOff; the old pods keep serving.
  Read it with oc logs POD -c flyway-migrate
</pre>

#### Clean up
```
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
```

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
