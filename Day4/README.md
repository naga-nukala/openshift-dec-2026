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
