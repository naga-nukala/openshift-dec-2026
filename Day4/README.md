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
- App code: ~/spring-ms (clone of https://github.com/tektutor/spring-ms.git)
- Lab files: ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code (solution/ and openshift/)
- Sections marked ADMIN need cluster-admin and run once per cluster, best the day before class.
  Trainees skip them
- Vault runs in dev mode with root token "root": fine for a classroom, never anywhere else
- Run the whole lab in ONE terminal. The helper functions (mkapp, show, fp, vault, fps) live only in that shell
</pre>

Note
<pre>
Five Deployments, one image, five ways to get the same password
- hello-microservice : Kubernetes Secret, as env vars then as mounted files
- hello-eso          : External Secrets Operator copies Vault into a Kubernetes Secret
- hello-vso          : Vault Secrets Operator does the same, plus a rollout restart on change
- hello-agent        : Vault Agent sidecar writes application.properties, no Kubernetes Secret at all
- hello-scv          : Spring Cloud Vault, the app logs in to Vault itself
</pre>

#### Get the code and add the secret properties with the solution files
The solution adds Spring Cloud Vault to pom.xml (off until the Spring Cloud Vault section), DbProperties.java, SecretController.java (/secret), and the configtree import of /etc/secrets/ in application.yaml
```
cd ~
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git

cd ~/openshift-dec-2026
git pull
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/solution

cp pom.xml Dockerfile ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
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
?? src/main/java/com/example/springboot/DbProperties.java
?? src/main/java/com/example/springboot/HelloProperties.java
?? src/main/java/com/example/springboot/SecretController.java
?? src/main/resources/
</pre>

Optional, if you have Java 21 and Maven: build and run locally
```
cd ~/spring-ms
mvn -q package -DskipTests
DB_USERNAME=hello_app DB_PASSWORD=Passw0rd-v1 java -jar target/spring-hello-1.0.jar &
sleep 15; curl -s localhost:8080/secret; echo
echo -n Passw0rd-v1 | sha256sum | cut -c1-8
kill %1
```

Expected output
<pre>
{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"systemEnvironment"}
0ceca767
</pre>

Note
<pre>
- /secret never returns the password. It returns the first 8 hex characters of its SHA-256 hash
- Same password, same fingerprint. That is how you compare passwords in this lab
</pre>

#### Build and deploy with S2I
oc login asks for the kubeadmin password
```
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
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
```

Define three shell helpers. mkapp creates another Deployment from the same image, show calls /secret inside a pod, fp computes a fingerprint on your machine
```
IMG=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
mkapp() { oc create deployment $1 --image=$IMG &&
    oc set probe deploy/$1 --readiness --initial-delay-seconds=5 \
      --get-url=http://:8081/actuator/health/readiness; }
show() { oc exec deploy/$1 -c $1 -- curl -s localhost:8080/secret; echo; }
fp() { echo -n "$1" | sha256sum | cut -c1-8; }
show hello-microservice
```

Expected output
<pre>
Uploading directory "." as binary input for the build ...
...
Push successful
deployment "hello-microservice" successfully rolled out
{"username":"not-set","passwordFingerprint":"f2ad4f69","passwordSource":"default in DbProperties.java"}
</pre>

Note
<pre>
- -c $1 in show picks the app container. From the Vault Agent section on, a pod has a second container
</pre>

#### Secrets overview
Create the database Secret. --type=kubernetes.io/basic-auth makes the API server insist on username and password keys
```
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1
```

From YAML. stringData takes plain text, the API server encodes it. hello-api-key.yaml is immutable
```
oc apply -f ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift/hello-api-key.yaml
```

Look at what is stored, and decode it
```
oc get secrets
oc get secret hello-db -o jsonpath='{.data}'; echo
oc get secret hello-db -o jsonpath='{.data.password}' | base64 -d; echo
oc extract secret/hello-db --to=-
```

Check who may read it. The default service account, which every pod runs as unless told otherwise, may not
```
oc auth can-i get secrets
oc auth can-i get secrets --as=system:serviceaccount:jegan:default
oc auth can-i get configmaps --as=system:serviceaccount:jegan:default
```

ADMIN - check whether the cluster encrypts Secrets in etcd
```
oc get apiserver cluster -o jsonpath='{.spec.encryption.type}'; echo
JP='{range .items[0].status.conditions[?(@.type=="Encrypted")]}'
JP+='{.reason}{"\n"}{.message}{"\n"}{end}'
oc get openshiftapiserver -o=jsonpath="$JP"
```

Expected output
<pre>
secret/hello-db created
secret/hello-api-key created

NAME                       TYPE                                  DATA   AGE
builder-dockercfg-x7k2m    kubernetes.io/dockercfg               1      6m
default-dockercfg-q9t4z    kubernetes.io/dockercfg               1      6m
deployer-dockercfg-h2n8c   kubernetes.io/dockercfg               1      6m
hello-api-key              Opaque                                1      8s
hello-db                   kubernetes.io/basic-auth              2      21s

{"password":"UGFzc3cwcmQtdjE=","username":"aGVsbG9fYXBw"}
Passw0rd-v1
# password
Passw0rd-v1
# username
hello_app

yes
no
no

aesgcm
EncryptionCompleted
All resources encrypted: routes.route.openshift.io, oauthaccesstokens.oauth.openshift.io, ...
</pre>

Note
<pre>
- base64 is encoding, not encryption. One base64 -d shows the password
- An empty encryption type, or identity, is the OpenShift default: Secrets sit in etcd as base64 only
- Secret types: Opaque (default), basic-auth, tls, dockerconfigjson (registry login),
  dockercfg (OpenShift, per service account), service-account-token (avoid, use short-lived tokens)
</pre>

#### Secrets as environment variables and mounted files
As environment variables. --prefix=DB_ gives DB_USERNAME and DB_PASSWORD, which Spring Boot maps to db.username and db.password
```
oc set env deploy/hello-microservice --from=secret/hello-db --prefix=DB_
oc rollout status deploy/hello-microservice
show hello-microservice
oc set env deploy/hello-microservice --list
oc exec deploy/hello-microservice -- env | grep ^DB_
```

Remove the variables and mount the Secret as files at /etc/secrets/db. The configtree import turns /etc/secrets/db/password into db.password
```
oc rollout pause deploy/hello-microservice
oc set env deploy/hello-microservice DB_USERNAME- DB_PASSWORD-
oc set volume deploy/hello-microservice --add --name=db --type=secret \
    --secret-name=hello-db --mount-path=/etc/secrets/db --default-mode=0440
oc rollout resume deploy/hello-microservice
oc rollout status deploy/hello-microservice
show hello-microservice
oc exec deploy/hello-microservice -- ls -lL /etc/secrets/db
oc exec deploy/hello-microservice -- id
```

Expected output
<pre>
deployment.apps/hello-microservice updated
{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"systemEnvironment"}
# deployments/hello-microservice, container hello-microservice
# DB_PASSWORD from secret hello-db, key password
# DB_USERNAME from secret hello-db, key username
DB_PASSWORD=Passw0rd-v1
DB_USERNAME=hello_app

{"username":"hello_app","passwordFingerprint":"0ceca767","passwordSource":"Config tree '/etc/secrets'"}
total 8
-r--r-----. 1 root 1000720000 11 Dec 10 10:21 password
-r--r-----. 1 root 1000720000  9 Dec 10 10:21 username
uid=1000720000(1000720000) gid=0(root) groups=0(root),1000720000
</pre>

Note
<pre>
Environment variables
- Anyone who can oc exec sees them, so do child processes, /proc/*/environ and crash dumps
- Never updated after a Secret change. Needs a new pod

Mounted files
- Only processes that can read the file. Stored in tmpfs, never on the node's disk
- Updated by the kubelet within about a minute (not with subPath)
- 0440 keeps the files readable by the pod's group (the project fsGroup) and nobody else
</pre>

#### ADMIN - install HashiCorp Vault 2.2.2 with Helm
global.openshift=true leaves out the fixed user IDs that restricted-v2 would reject. The injector is on by default
```
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update
helm install vault hashicorp/vault --version 0.35.0 \
    --namespace vault --create-namespace \
    --set global.openshift=true \
    --set server.dev.enabled=true \
    --set server.dev.devRootToken=root
oc -n vault get pods
oc -n vault get pod vault-0 -o jsonpath='{.metadata.annotations.openshift\.io/scc}'; echo
oc -n vault exec vault-0 -- vault status
```

#### HashiCorp Vault overview
Start a pod with the vault CLI in your project, and wrap it in a shell function so vault works as if installed locally
```
oc project jegan
oc run vault-cli --image=docker.io/hashicorp/vault:2.2.2 \
    --env=VAULT_ADDR=http://vault.vault.svc:8200 --env=VAULT_TOKEN=root \
    --command -- sleep infinity
oc wait --for=condition=Ready pod/vault-cli
vault() { oc exec -i vault-cli -- vault "$@"; }
vault status
```

Write your first secret, under your own user name
```
vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v1
vault kv get secret/jegan/hello
vault kv get -field=password secret/jegan/hello; echo
```

See versioning. Change the password, read both versions, then put the first value back as version 3
```
vault kv patch secret/jegan/hello password=Typo-Oops
vault kv get -version=1 -field=password secret/jegan/hello; echo
vault kv get -version=2 -field=password secret/jegan/hello; echo
vault kv rollback -version=1 secret/jegan/hello
vault kv metadata get secret/jegan/hello | grep -E 'current_version|max_versions'
```

See the REST call behind a command
```
vault kv get -output-curl-string secret/jegan/hello
```

Expected output
<pre>
NAME                                    READY   STATUS    RESTARTS   AGE
vault-0                                 1/1     Running   0          45s
vault-agent-injector-6f9c8d7b5c-2xkpl   1/1     Running   0          45s
restricted-v2

Key             Value
---             -----
Seal Type       shamir
Initialized     true
Sealed          false
...
Version         2.2.2
Storage Type    inmem
...

====== Secret Path ======
secret/data/jegan/hello
...
====== Data ======
Key         Value
---         -----
password    Vault-Passw0rd-v1
username    hello_app
Vault-Passw0rd-v1

...
version            2
Vault-Passw0rd-v1
Typo-Oops
...
version            3
current_version         3
max_versions            0

curl -H "X-Vault-Request: true" -H "X-Vault-Token: $(vault print token)" http://vault.vault.svc:8200/v1/secret/data/jegan/hello
</pre>

Note
<pre>
- Secrets engine: a plugin at a path. secret/ is KV version 2: key-value data with versions
- Auth method: how a client proves who it is. Pods use their service account token
- Token: what a login returns. Carries policies and a TTL
- Policy: HCL rules that grant read, create, update, list, delete on paths. Everything else is denied
- The CLI hides the data/ segment KV v2 adds. Policies and templates must include it: secret/data/jegan/hello
- max_versions 0 means the engine default, 10 versions
</pre>

#### ADMIN - enable Vault Kubernetes authentication
Vault calls the TokenReview API with its own service account. The Helm chart already bound it to system:auth-delegator
```
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault auth enable kubernetes
oc -n vault exec vault-0 -- env VAULT_TOKEN=root vault write auth/kubernetes/config \
    kubernetes_host=https://kubernetes.default.svc:443
oc get clusterrolebinding vault-server-binding -o jsonpath='{.roleRef.name}'; echo
```

#### Vault Kubernetes authentication
Note
<pre>
pod (SA hello-vault) --JWT--> Vault auth/kubernetes/login (role jegan-hello)
                               Vault --TokenReview--> API server: "valid, jegan/hello-vault"
                               Vault checks role: SA name and namespace bound? yes
pod <--Vault token, policy jegan-hello-read, TTL 1h--
</pre>

Create the service account your Vault-aware Deployments will use, a policy that may only read your one secret, and the role that ties them together
```
oc create serviceaccount hello-vault

vault policy write jegan-hello-read - < ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift/vault/hello-read-policy.hcl

vault write auth/kubernetes/role/jegan-hello \
    bound_service_account_names=hello-vault \
    bound_service_account_namespaces=jegan \
    token_policies=jegan-hello-read \
    token_ttl=1h
```

Log in by hand, as a pod would. oc create token issues the same kind of JWT the kubelet mounts
```
JWT=$(oc create token hello-vault)
echo $JWT | jq -R 'split(".")[1] | gsub("-";"+") | gsub("_";"/")
    | @base64d | fromjson | {iss,sub,aud,exp}'
vault write auth/kubernetes/login role=jegan-hello jwt=$JWT
```

Use the Vault token you got back. It can read your secret and nothing else
```
VT=$(vault write -field=token auth/kubernetes/login role=jegan-hello jwt=$JWT)
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv get -field=username secret/jegan/hello; echo
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv put secret/jegan/hello password=hacked
oc exec vault-cli -- env VAULT_TOKEN=$VT vault kv get secret/user99/hello
```

Try a service account the role does not name
```
vault write auth/kubernetes/login role=jegan-hello jwt=$(oc create token default)
```

Expected output
<pre>
serviceaccount/hello-vault created
Success! Uploaded policy: jegan-hello-read
WARNING! The following warnings were returned from Vault:

  * Role jegan-hello does not have an audience configured. ...

{
  "iss": "https://kubernetes.default.svc",
  "sub": "system:serviceaccount:jegan:hello-vault",
  "aud": ["https://kubernetes.default.svc"],
  "exp": 1765366871
}
Key                                       Value
---                                       -----
token                                     hvs.CAESILgKf96ndiKiZmm...
token_duration                            1h
token_policies                            ["default" "jegan-hello-read"]
token_meta_role                           jegan-hello
token_meta_service_account_name           hello-vault
token_meta_service_account_namespace      jegan
...
hello_app
Error writing data to secret/data/jegan/hello: Error making API request.
...
Code: 403. Errors:

* permission denied
Error reading secret/data/user99/hello: Error making API request.
...
* permission denied

Error writing data to auth/kubernetes/login: Error making API request.
...
Code: 403. Errors:

* service account name not authorized
</pre>

Note
<pre>
- The audience warning is harmless here. In production add audience=vault to the role
</pre>

#### ADMIN - install the External Secrets Operator
Console: Operators > OperatorHub > External Secrets Operator for Red Hat OpenShift, channel stable-v1. Or from the CLI
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc create namespace external-secrets-operator
oc apply -f admin/external-secrets-operator.yaml
oc -n external-secrets-operator get csv -w
```

Press Ctrl+C when the CSV shows Succeeded. ESO itself starts only when the ExternalSecretsConfig named cluster exists. This one also opens egress to Vault on port 8200, which the operator blocks by default
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f admin/externalsecretsconfig.yaml
oc -n external-secrets get pods
oc get crd | grep external-secrets.io
```

#### External Secrets Operator
Create the SecretStore (where Vault is and how to log in) and the ExternalSecret (which keys go into the new Secret hello-db-eso, re-read every 30 seconds)
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f eso-secretstore.yaml
oc get secretstore vault
oc apply -f eso-externalsecret.yaml
oc get externalsecret hello-db-eso
oc extract secret/hello-db-eso --to=-
```

Deploy hello-eso and mount the synced Secret exactly as before
```
mkapp hello-eso
oc set volume deploy/hello-eso --add --name=db --type=secret \
    --secret-name=hello-db-eso --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-eso
show hello-eso
```

Expected output
<pre>
NAME                                               READY   STATUS    RESTARTS   AGE
external-secrets-6c8f9d7b6d-tq5wz                  1/1     Running   0          2m
external-secrets-cert-controller-7d9b6c5f8-x2l7n   1/1     Running   0          2m
external-secrets-webhook-5f7c9b8d6-m4kqp           1/1     Running   0          2m

secretstore.external-secrets.io/vault created
NAME    AGE   STATUS   CAPABILITIES   READY
vault   5s    Valid    ReadWrite      True

externalsecret.external-secrets.io/hello-db-eso created
NAME           STORETYPE     STORE   REFRESH INTERVAL   STATUS         READY
hello-db-eso   SecretStore   vault   30s                SecretSynced   True
# password
Vault-Passw0rd-v1
# username
hello_app

deployment.apps/hello-eso created
deployment "hello-eso" successfully rolled out
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"Config tree '/etc/secrets'"}
</pre>

Note
<pre>
- a53fdf62 is fp Vault-Passw0rd-v1. Same app code, same mount, only the origin of the Secret changed
- ClusterSecretStore is the cluster-wide variant an admin can offer to every project
</pre>

#### ADMIN - install the Vault Secrets Operator
Console: Operators > OperatorHub > Vault Secrets Operator, All namespaces. Or from the CLI. Check the default channel first, and edit channel: in the file if it is not stable
```
oc get packagemanifest vault-secrets-operator -n openshift-marketplace \
    -o jsonpath='{.status.defaultChannel}{"\n"}'
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f admin/vault-secrets-operator.yaml
oc -n openshift-operators get csv | grep -i vault
oc get crd | grep secrets.hashicorp.com
```

#### Vault Secrets Operator
Create the connection and auth objects. They reuse the role and service account from Vault Kubernetes authentication
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f vso-connection-auth.yaml
```

Create the Deployment first, then the VaultStaticSecret that feeds it. rolloutRestartTargets restarts hello-vso whenever the data changes. The pod waits in ContainerCreating for a few seconds until the Secret exists
```
mkapp hello-vso
oc set volume deploy/hello-vso --add --name=db --type=secret \
    --secret-name=hello-db-vso --mount-path=/etc/secrets/db --default-mode=0440
oc apply -f vso-vaultstaticsecret.yaml
oc rollout status deploy/hello-vso
oc get vaultauth,vaultstaticsecret
oc describe vaultstaticsecret hello-db-vso | tail -4
show hello-vso
```

Expected output
<pre>
vaultconnection.secrets.hashicorp.com/vault created
vaultauth.secrets.hashicorp.com/hello-vso created
deployment.apps/hello-vso created
...
vaultstaticsecret.secrets.hashicorp.com/hello-db-vso created
deployment "hello-vso" successfully rolled out
NAME                                         AGE
vaultauth.secrets.hashicorp.com/hello-vso    40s

NAME                                                  AGE
vaultstaticsecret.secrets.hashicorp.com/hello-db-vso  12s

Events:
  Type    Reason         Age   From               Message
  ----    ------         ----  ----               -------
  Normal  SecretSynced   12s   VaultStaticSecret  Secret synced
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"Config tree '/etc/secrets'"}
</pre>

Note
<pre>
- VSO also stores the full Vault response as _raw: oc get secret hello-db-vso -o jsonpath='{.data}' | jq 'keys'
- Give each app its own VaultAuth and service account, so revoking one leaves the others alone
</pre>

#### Vault Agent Injector
Create the Deployment, give it the service account Vault trusts, and point Spring Boot at /vault/secrets/
```
mkapp hello-agent
oc rollout pause deploy/hello-agent
oc set serviceaccount deploy/hello-agent hello-vault
oc set env deploy/hello-agent SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/vault/secrets/
```

Apply the annotations from hello-agent-patch.yaml. The {{ }} template inside is for the Vault Agent, not your shell
```
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc patch deploy/hello-agent --patch-file=hello-agent-patch.yaml
oc rollout resume deploy/hello-agent
oc rollout status deploy/hello-agent
```

Look at what the webhook did to the pod
```
oc get pods -l app=hello-agent
JP='{.items[0].spec.initContainers[*].name} | {.items[0].spec.containers[*].name}{"\n"}'
oc get pod -l app=hello-agent -o jsonpath="$JP"
oc exec deploy/hello-agent -c hello-agent -- cat /vault/secrets/application.properties
show hello-agent
oc logs deploy/hello-agent -c vault-agent | grep -E 'rendered|executing'
```

Expected output
<pre>
deployment.apps/hello-agent patched
deployment "hello-agent" successfully rolled out
NAME                           READY   STATUS    RESTARTS   AGE
hello-agent-5c7d9f6b8-kq2rz    2/2     Running   0          40s
vault-agent-init | hello-agent vault-agent
db.username=hello_app
db.password=Vault-Passw0rd-v1
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"Config resource 'file [/vault/secrets/application.properties]' via location 'optional:file:/vault/secrets/'"}
... agent: (runner) rendered "(dynamic)" => "/vault/secrets/application.properties"
... agent: (runner) executing command "[\"wget -qO- ...\"]" from "(dynamic)" => "/vault/secrets/application.properties"
</pre>

Note
<pre>
- 2/2: an init container plus a vault-agent sidecar. oc get secrets shows no new Secret
- agent-set-security-context "false" lets the SCC pick the UID. Never grant anyuid to make it work
- The webhook's failurePolicy is Ignore: if the injector is down, pods start 1/1 with not-set. Check READY
- The agent asks for 250m CPU and 64Mi per pod. agent-pre-populate-only "true" suits Jobs
</pre>

#### Spring Cloud Vault
Create hello-scv with the hello-vault service account and switch Spring Cloud Vault on. None of these values is secret
```
mkapp hello-scv
oc rollout pause deploy/hello-scv
oc set serviceaccount deploy/hello-scv hello-vault
oc set env deploy/hello-scv \
    SPRING_CLOUD_VAULT_ENABLED=true \
    SPRING_CLOUD_VAULT_URI=http://vault.vault.svc:8200 \
    SPRING_CLOUD_VAULT_AUTHENTICATION=KUBERNETES \
    SPRING_CLOUD_VAULT_KUBERNETES_ROLE=jegan-hello \
    SPRING_CLOUD_VAULT_FAIL_FAST=true \
    SPRING_CONFIG_IMPORT=vault://secret/jegan/hello \
    'DB_USERNAME=${username}' 'DB_PASSWORD=${password}'
oc rollout resume deploy/hello-scv
oc rollout status deploy/hello-scv
show hello-scv
oc logs deploy/hello-scv | grep -iE 'vault|Started'
```

Expected output
<pre>
deployment "hello-scv" successfully rolled out
{"username":"hello_app","passwordFingerprint":"a53fdf62","passwordSource":"systemEnvironment -> secret/jegan/hello"}
... Started Application in 4.1 seconds (process running for 4.9)
</pre>

Note
<pre>
- DB_PASSWORD holds only the placeholder ${password}. The value comes from Vault
- vault://secret/jegan/hello reads that one path. Spring Cloud Vault adds the KV v2 data/ itself
- FAIL_FAST=true: a failed login crashes the pod and stops the rollout, instead of starting with "${password}"
- The single quotes stop your shell from expanding ${password}
</pre>

#### Secret rotation
Define a helper that prints every Deployment's fingerprint, and take a baseline
```
fps() { for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    F=$(oc exec deploy/$d -c $d -- curl -s localhost:8080/secret | jq -r .passwordFingerprint)
    printf '%-20s %s\n' $d "$F"; done; }
fps
fp Vault-Passw0rd-v2; fp Passw0rd-v2
```

Rotate. Write version 2 in Vault, and change the plain Kubernetes Secret too
```
vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v2
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v2 \
    --dry-run=client -o yaml | oc apply -f -
```

Wait two minutes and look again, without doing anything else
```
sleep 120; fps
oc get pods -l app=hello-vso
oc extract secret/hello-db-eso --keys=password --to=-
oc exec deploy/hello-eso -- cat /etc/secrets/db/password; echo
```

The two Kubernetes Secret apps have the new file but keep the old value in memory, and Spring Cloud Vault read Vault only at startup. Refresh those three
```
for d in hello-microservice hello-eso hello-scv; do
    R=$(oc exec deploy/$d -c $d -- curl -s -X POST localhost:8081/actuator/refresh)
    echo "$d $R"; done
fps
```

Expected output
<pre>
hello-microservice   0ceca767
hello-eso            a53fdf62
hello-vso            a53fdf62
hello-agent          a53fdf62
hello-scv            a53fdf62
bd710218
5ecad083

# after two minutes
hello-microservice   0ceca767
hello-eso            a53fdf62
hello-vso            bd710218
hello-agent          bd710218
hello-scv            a53fdf62
NAME                         READY   STATUS    RESTARTS   AGE
hello-vso-7f8c6d9b4-w9xkt    1/1     Running   0          95s
Vault-Passw0rd-v2
Vault-Passw0rd-v2

hello-microservice ["db.password"]
hello-eso ["db.password"]
hello-scv ["password"]
hello-microservice   5ecad083
hello-eso            bd710218
hello-vso            bd710218
hello-agent          bd710218
hello-scv            bd710218
</pre>

Note
<pre>
- hello-vso got new pods by itself (VSO rollout restart)
- hello-agent changed in place (the agent re-rendered the file and called /actuator/refresh)
- The other three kept the old password until the refresh
</pre>

#### Compare the options
<pre>
Kubernetes Secret
- Vault login by: nobody. The Secret is the only copy
- After rotation: file updates, app needs refresh or restart
- Use when: few secrets, one cluster, no audit needs

External Secrets Operator
- Vault login by: the ESO controller. Synced into a Kubernetes Secret
- After rotation: Secret updates, app needs refresh or restart
- Use when: many stores (Vault, AWS, Azure, GCP) behind one API

Vault Secrets Operator
- Vault login by: the VSO controller. Synced into a Kubernetes Secret
- After rotation: automatic rolling restart
- Use when: Vault only, dynamic secrets and PKI as Secrets

Vault Agent Injector
- Vault login by: a sidecar in each pod. No Kubernetes Secret
- After rotation: file re-rendered, a command can trigger reload
- Use when: secrets must never land in etcd, templated config files

Spring Cloud Vault
- Vault login by: the app. No Kubernetes Secret
- After rotation: /actuator/refresh, leases renewed by the library
- Use when: Spring apps that want dynamic secrets and no extra infrastructure
</pre>

#### Clean up
Remove your Vault objects while the vault-cli pod still exists, then delete the project
```
vault kv metadata delete secret/jegan/hello
vault delete auth/kubernetes/role/jegan-hello
vault policy delete jegan-hello-read
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
oc get project jegan
```

Expected output
<pre>
Success! Data deleted (if it existed) at: secret/metadata/jegan/hello
Success! Data deleted (if it existed) at: auth/kubernetes/role/jegan-hello
Success! Deleted policy: jegan-hello-read
project.project.openshift.io "jegan" deleted
Error from server (NotFound): namespaces "jegan" not found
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
